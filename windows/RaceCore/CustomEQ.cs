// A user-defined EQ curve and its editing modes. Mirror of android/race CustomEQ.kt and FlyEQ/Sources/CustomEQ.swift.
// The Windows app does not store slot or "Find my sound" data yet; those fields come with the features.

namespace FlyEQ.Race;

/// <summary>How a custom EQ is edited: three tone controls, ten fixed bands, or free parametric bands.</summary>
public enum EQMode { Basic = 0, Graphic = 1, Parametric = 2 }

internal static class Rounding
{
    /// <summary>Whole-number rounding like Swift's <c>rounded()</c> (half away from zero).</summary>
    public static double Whole(this double v) => v >= 0 ? Math.Floor(v + 0.5) : -Math.Floor(-v + 0.5);

    public static bool SameBands(this IReadOnlyList<PEQBand> a, IReadOnlyList<PEQBand> b) => a.SequenceEqual(b);
}

/// <summary>
/// A user-defined EQ curve. Only parameters, never raw RACE bytes (CLAUDE.md, Phase 5): the app always builds the
/// command itself via <see cref="FlyccCommand.RealtimePEQ"/>, which validates every value.
/// </summary>
public sealed record CustomEQ
{
    public string Id { get; init; } = Guid.NewGuid().ToString();
    public required string Name { get; init; }
    public required IReadOnlyList<PEQBand> Bands { get; init; }
    public EQMode Mode { get; init; } = EQMode.Graphic;

    /// <summary>Bass, mid and treble in dB (<see cref="ToneEQ"/>); only meaningful in <see cref="EQMode.Basic"/>, where it defines the bands.</summary>
    public IReadOnlyList<double> Tone { get; init; } = [0.0, 0.0, 0.0];

    /// <summary>The factory tuning the bands are added to (null = flat). <c>0x0E03</c> replaces the preset curve.</summary>
    public EQPreset? Base { get; init; } = EQPreset.SlEq;

    /// <summary>Colour theme of the share card; null = derived from the id.</summary>
    public int? Theme { get; init; }

    public bool Equals(CustomEQ? o) =>
        o is not null && o.Id == Id && o.Name == Name && o.Bands.SameBands(Bands) && o.Mode == Mode &&
        o.Tone.SequenceEqual(Tone) && o.Base == Base && o.Theme == Theme;

    public override int GetHashCode() => HashCode.Combine(Id, Name, Mode, Base);

    /// <summary>Values clamped and band count limited, so a stored or edited curve is always sendable, and the mode consistent.</summary>
    public CustomEQ Sanitized
    {
        get
        {
            var b = Bands.Take(AirohaPEQ.MaxBands).Select(x => x.Clamped).ToList();
            if (b.Count == 0) b = GraphicEQ.Bands([]);
            var t = Enumerable.Range(0, 3).Select(i => i < Tone.Count ? Math.Clamp(Tone[i].Whole(), ToneEQ.Min, ToneEQ.Max) : 0.0).ToList();
            var m = Mode;
            if (m != EQMode.Parametric && !GraphicEQ.Matches(b)) m = EQMode.Parametric;
            if (m == EQMode.Basic && !b.SameBands(ToneEQ.Bands(t))) m = EQMode.Graphic;
            return this with { Bands = b, Tone = t, Mode = m };
        }
    }

    /// <summary>Whether switching to target keeps the curve exactly (otherwise the app asks first).</summary>
    public bool SwitchIsLossless(EQMode target) => target switch
    {
        EQMode.Parametric => true,
        EQMode.Graphic => Mode != EQMode.Parametric || GraphicEQ.Matches(Bands),
        _ => Mode == EQMode.Basic || Bands.SameBands(ToneEQ.Bands(Tone)) || ToneEQ.Represents(Bands),
    };

    /// <summary>Switches the editing mode. Going to a simpler mode approximates the curve.</summary>
    public CustomEQ WithMode(EQMode target)
    {
        switch (target)
        {
            case EQMode.Parametric:
                return this with { Mode = target };
            case EQMode.Graphic:
                return this with { Mode = target, Bands = GraphicEQ.Matches(Bands) ? Bands : GraphicEQ.Approximating(Bands) };
            default:
                // Unchanged since basic mode: keep the stored tone values (rounding makes the fit ambiguous).
                var t = !Bands.SameBands(ToneEQ.Bands(Tone))
                    ? ToneEQ.Fit(GraphicEQ.Matches(Bands) ? Bands : GraphicEQ.Approximating(Bands))
                    : Tone.ToList();
                return this with { Mode = target, Tone = t, Bands = ToneEQ.Bands(t) };
        }
    }

    /// <summary>Basic mode: sets one tone control and rebuilds the bands from it.</summary>
    public CustomEQ WithTone(int index, double gain)
    {
        var t = Tone.ToList();
        t[index] = Math.Clamp(gain.Whole(), ToneEQ.Min, ToneEQ.Max);
        return this with { Tone = t, Bands = ToneEQ.Bands(t) };
    }

    /// <summary>Graphic mode: sets one of the ten bands (whole dB).</summary>
    public CustomEQ WithGraphicGain(int index, double gain)
    {
        var g = Bands.Select(b => b.Gain).ToList();
        g[index] = Math.Clamp(gain.Whole(), GraphicEQ.Min, GraphicEQ.Max);
        return this with { Bands = GraphicEQ.Bands(g) };
    }

    /// <summary>Back to 0 dB: basic stays basic, everything else becomes ten flat bands.</summary>
    public CustomEQ Reset() => this with
    {
        Tone = [0.0, 0.0, 0.0],
        Bands = Mode == EQMode.Basic ? ToneEQ.Bands([0.0, 0.0, 0.0]) : GraphicEQ.Bands([]),
        Mode = Mode == EQMode.Parametric ? EQMode.Graphic : Mode,
    };

    /// <summary>A flat new curve on top of base (the preset that is playing, so the sound does not change when applied).</summary>
    public static CustomEQ New(string name, EQPreset? @base = EQPreset.SlEq) =>
        new() { Name = name, Bands = ToneEQ.Bands([0.0, 0.0, 0.0]), Mode = EQMode.Basic, Base = @base };

    /// <summary>A new band in the widest gap between the existing ones (log scale).</summary>
    public static PEQBand NextBand(IReadOnlyList<PEQBand> after)
    {
        var lo = Math.Log10(AirohaPEQ.FrequencyMin);
        var hi = Math.Log10(AirohaPEQ.FrequencyMax);
        var points = new[] { lo }.Concat(after.Select(b => Math.Log10(b.Frequency)).Order()).Append(hi).ToList();
        var gap = 0.0;
        var mid = (lo + hi) / 2;
        for (var i = 0; i + 1 < points.Count; i++)
            if (points[i + 1] - points[i] > gap) { gap = points[i + 1] - points[i]; mid = (points[i] + points[i + 1]) / 2; }
        return new PEQBand(Math.Round(Math.Pow(10.0, mid), MidpointRounding.AwayFromZero), 0.0, 1.0);
    }
}

/// <summary>Basic mode: three tone controls spread over the ten graphic bands with soft overlaps.</summary>
public static class ToneEQ
{
    public const double Min = -6.0, Max = 6.0;

    /// <summary>Share of each tone control per graphic band (32 Hz … 16 kHz).</summary>
    public static readonly double[][] Weights =
    [
        [0.85, 0.85, 0.65, 0.25, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
        [0.0, 0.0, 0.1, 0.45, 0.8, 0.8, 0.55, 0.15, 0.0, 0.0],
        [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.15, 0.55, 0.85, 0.85],
    ];

    public static List<double> Gains(IReadOnlyList<double> tone) => Enumerable.Range(0, GraphicEQ.Frequencies.Length).Select(i =>
    {
        var acc = 0.0;
        for (var k = 0; k < 3; k++) acc += Weights[k][i] * (k < tone.Count ? tone[k] : 0.0);
        return acc.Whole();
    }).ToList();

    public static List<PEQBand> Bands(IReadOnlyList<double> tone) => GraphicEQ.Bands(Gains(tone));

    /// <summary>Tone values that come closest to the given graphic bands (least squares, then rounded and clamped).</summary>
    public static List<double> Fit(IReadOnlyList<PEQBand> bands)
    {
        var g = bands.Select(b => b.Gain).ToList();
        var a = Enumerable.Range(0, 3).Select(r => Enumerable.Range(0, 3).Select(c => Weights[r].Select((w, i) => w * Weights[c][i]).Sum()).ToArray()).ToArray();
        var b = Enumerable.Range(0, 3).Select(r => Weights[r].Select((w, i) => w * (i < g.Count ? g[i] : 0.0)).Sum()).ToArray();
        static double Det(double[][] m) =>
            m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1]) - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0]) +
            m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0]);
        var d = Det(a);
        return Enumerable.Range(0, 3).Select(k =>
        {
            var m = Enumerable.Range(0, 3).Select(r => { var row = (double[])a[r].Clone(); row[k] = b[r]; return row; }).ToArray();
            return Math.Clamp((Det(m) / d).Whole(), Min, Max);
        }).ToList();
    }

    /// <summary>True when the bands are exactly what some tone setting produces.</summary>
    public static bool Represents(IReadOnlyList<PEQBand> bands) => GraphicEQ.Matches(bands) && Bands(Fit(bands)).SameBands(bands);
}

/// <summary>Ten octave bands at fixed frequencies, gain in whole dB.</summary>
public static class GraphicEQ
{
    public static readonly double[] Frequencies = [32.0, 64.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0];
    public static readonly string[] Labels = ["32", "64", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"];

    /// <summary>One octave wide (Q ≈ 1.41), so neighbouring bands blend into a smooth curve.</summary>
    public const double Q = 1.4;
    public const double Min = -12.0, Max = 12.0;

    /// <summary>Ten bands from the given gains (missing ones are 0 dB).</summary>
    public static List<PEQBand> Bands(IReadOnlyList<double> gains) =>
        Frequencies.Select((f, i) => new PEQBand(f, Math.Clamp(i < gains.Count ? gains[i] : 0.0, Min, Max), Q)).ToList();

    public static bool Matches(IReadOnlyList<PEQBand> bands) =>
        bands.Count == Frequencies.Length &&
        bands.Select((b, i) => b.Frequency == Frequencies[i] && b.Q == Q && b.Gain >= Min && b.Gain <= Max && b.Gain == b.Gain.Whole()).All(x => x);

    /// <summary>
    /// The nearest simple curve for any set of bands. Neighbouring octave bands overlap, so the gains are solved so
    /// that the summed response at the ten frequencies matches, instead of copying the response values.
    /// </summary>
    public static List<PEQBand> Approximating(IReadOnlyList<PEQBand> bands)
    {
        var target = AirohaPEQ.ResponseDB(bands, Frequencies);
        var gains = target.ToList();
        for (var it = 0; it < 12; it++)
        {
            var now = AirohaPEQ.ResponseDB(Bands(gains), Frequencies);
            gains = gains.Select((g, i) => Math.Clamp(g + 0.7 * (target[i] - now[i]), Min, Max)).ToList();
        }
        return Bands(gains.Select(g => g.Whole()).ToList());
    }
}

/// <summary>Display helpers shared by the editor.</summary>
public static class BandText
{
    public static string Frequency(double f) =>
        f >= 1000 ? $"{(f / 1000).ToString("0.#", System.Globalization.CultureInfo.CurrentCulture)} kHz" : $"{Math.Round(f, MidpointRounding.AwayFromZero):0} Hz";

    public static string Gain(double g) =>
        $"{(g >= 0 ? "+" : "−")}{Math.Abs(g).ToString("0.0", System.Globalization.CultureInfo.CurrentCulture)} dB";
}
