// Airoha PEQ coefficients (libnative-peq.so) and the DSP_REALTIME_PEQ (0x0E03) payload.
//
// C# mirror of android/race AirohaPeq.kt and RaceKit/AirohaPEQ.swift, themselves a port of PairFree's AirohaPeq.kt
// (https://github.com/Omega-Destroyer/PairFree, android/protocol/.../protocol/airoha/AirohaPeq.kt,
// commit abfea19cf699), Copyright (c) the PairFree authors, GPL-3.0. Checked bit for bit against the library's own
// output (shared/fixtures/airoha-peq-vectors.json). FlyEQ is GPL-3.0 (see LICENSE).

using System.Numerics;

namespace FlyEQ.Race;

/// <summary>One peaking band: frequency in Hz, gain in dB, Q.</summary>
public sealed record PEQBand(double Frequency, double Gain, double Q)
{
    /// <summary>Clamped into what the SDK's own screen allows.</summary>
    public PEQBand Clamped => new(
        Math.Clamp(Frequency, AirohaPEQ.FrequencyMin, AirohaPEQ.FrequencyMax),
        Math.Clamp(Gain, AirohaPEQ.GainMin, AirohaPEQ.GainMax),
        Math.Clamp(Q, AirohaPEQ.QMin, AirohaPEQ.QMax));
}

public class PEQException(string message) : Exception(message);

public sealed class PEQInvalidException(string message) : PEQException(message);

public sealed class PEQLibraryRefusedException(int code) : PEQException($"PEQ library: code {code}")
{
    public int Code { get; } = code;
}

public sealed record RealtimeBlock(int RateID, short[] Shorts);

public static class AirohaPEQ
{
    // Limits from the SDK's PEQ screen (PeqFragment): up to 10 bands, gain -12 ... +12 dB.
    public const int MaxBands = 10;
    public const double GainMin = -12.0, GainMax = 12.0;
    public const double FrequencyMin = 20.0, FrequencyMax = 20000.0;
    public const double QMin = 0.1, QMax = 10.0;
    public const double MasterMin = -12.0, MasterMax = 0.0;

    /// <summary>Airoha SDK rate ids (com.airoha.libpeq.constant.Rate).</summary>
    public static readonly IReadOnlyDictionary<double, int> RateIDs = new Dictionary<double, int>
    {
        [32000.0] = 0, [44100.0] = 1, [48000.0] = 2, [16000.0] = 3, [8000.0] = 4, [88200.0] = 5, [96000.0] = 6,
    };

    /// <summary>Rates sent in the realtime command (the SDK's default, verified on the buds).</summary>
    public static readonly IReadOnlyList<double> RealtimeRates = [44100.0, 48000.0];

    /// <summary>Rates the library has tables for.</summary>
    private static readonly HashSet<double> LibraryRates = [32000.0, 44100.0, 48000.0, 88200.0, 96000.0];

    // ---- Payload

    public static void Validate(IReadOnlyList<PEQBand> bands, double masterGain = 0.0)
    {
        if (bands.Count < 1 || bands.Count > MaxBands) throw new PEQInvalidException($"1 to {MaxBands} bands allowed, not {bands.Count}");
        foreach (var b in bands)
        {
            if (!(b.Frequency >= FrequencyMin && b.Frequency <= FrequencyMax)) throw new PEQInvalidException($"frequency {b.Frequency} Hz out of range");
            if (!(b.Gain >= GainMin && b.Gain <= GainMax)) throw new PEQInvalidException($"gain {b.Gain} dB out of range");
            if (!(b.Q >= QMin && b.Q <= QMax)) throw new PEQInvalidException($"Q {b.Q} out of range");
        }
        if (!(masterGain >= MasterMin && masterGain <= MasterMax)) throw new PEQInvalidException($"master gain {masterGain} dB out of range");
    }

    /// <summary>
    /// Payload of <c>0x0E03</c> as PeqStageRealTimeUpdate builds it:
    /// <c>00 | block count u16 LE | 00 00 | blocks</c>, block = <c>rate id u16 | short count u16 | shorts</c> (all LE).
    /// <paramref name="rates"/>: block order; Flycc's saved slots use 48 kHz first (<see cref="PEQSlots.Rates"/>).
    /// </summary>
    public static byte[] RealtimePayload(IReadOnlyList<PEQBand> bands, double masterGain = 0.0, IReadOnlyList<double>? rates = null)
    {
        rates ??= RealtimeRates;
        Validate(bands, masterGain);
        var raw = bands.Select(b => (b.Frequency, b.Gain, b.Frequency / b.Q)).ToList();
        var parts = new List<byte[]> { Bytes.Concat(Bytes.Of(0), Bytes.Le16(rates.Count), Bytes.Of(0, 0)) };
        foreach (var fs in rates)
        {
            var (code, shorts) = Coefficients(fs, raw, masterGain);
            if (code != 0 || shorts == null) throw new PEQLibraryRefusedException(code);
            parts.Add(Bytes.Concat(Bytes.Le16(RateIDs[fs]), Bytes.Le16(shorts.Length)));
            var b = new byte[2 * shorts.Length];
            for (var i = 0; i < shorts.Length; i++)
            {
                b[2 * i] = (byte)(shorts[i] & 0xFF);
                b[2 * i + 1] = (byte)((shorts[i] >> 8) & 0xFF);
            }
            parts.Add(b);
        }
        return Bytes.Concat([.. parts]);
    }

    /// <summary>Inverse of <see cref="RealtimePayload"/> (outgoing guard, tests). Null when malformed.</summary>
    public static List<RealtimeBlock>? ParseRealtimePayload(byte[] p)
    {
        if (p.Length < 5 || p[0] != 0 || p[3] != 0 || p[4] != 0) return null;
        var count = p.U16(1);
        var off = 5;
        var blocks = new List<RealtimeBlock>();
        for (var c = 0; c < count; c++)
        {
            if (off + 4 > p.Length) return null;
            var rate = p.U16(off);
            var n = p.U16(off + 2);
            off += 4;
            if (off + 2 * n > p.Length) return null;
            var s = new short[n];
            for (var i = 0; i < n; i++) s[i] = unchecked((short)p.U16(off + 2 * i));
            blocks.Add(new RealtimeBlock(rate, s));
            off += 2 * n;
        }
        return off == p.Length ? blocks : null;
    }

    // ---- Display

    /// <summary>Ideal response in dB of the bands at the given frequencies (for drawing; the buds get the quantized version).</summary>
    public static double[] ResponseDB(IReadOnlyList<PEQBand> bands, double[] at, double sampleRate = 48000.0)
    {
        var o = new double[at.Length];
        for (var i = 0; i < at.Length; i++)
        {
            var f = at[i];
            var sum = 0.0;
            foreach (var b in bands)
            {
                var a = Math.Pow(10.0, b.Gain / 40);
                var w0 = 2 * Math.PI * b.Frequency / sampleRate;
                var alpha = Math.Sin(w0) / (2 * b.Q);
                var c = Math.Cos(w0);
                var w = 2 * Math.PI * f / sampleRate;
                double cw = Math.Cos(w), sw = Math.Sin(w), c2w = Math.Cos(2 * w), s2w = Math.Sin(2 * w);
                var nr = (1 + alpha * a) - 2 * c * cw + (1 - alpha * a) * c2w;
                var ni = 2 * c * sw - (1 - alpha * a) * s2w;
                var dr = (1 + alpha / a) - 2 * c * cw + (1 - alpha / a) * c2w;
                var di = 2 * c * sw - (1 - alpha / a) * s2w;
                sum += 10 * Math.Log10((nr * nr + ni * ni) / (dr * dr + di * di));
            }
            o[i] = sum;
        }
        return o;
    }

    // ---- Library port

    private const double TwoPi = 6.283185307179586;
    private const double Q23 = 8388608.0;
    private const double Q22 = 4194304.0;
    private const double ClampLow = -8388608.0;
    private const double ClampHigh = 8388607.0;
    private const double Headroom = 1.19;
    private const double RoomDB = 18.0618;

    /// <summary>
    /// NativePeq.setParam, setPeqPoint per band, generateCofe, changeRescaleCofe(master), getCofeParam at fs.
    /// Bands as (Hz, dB, bandwidth in Hz). Returns the library's code (0, -1 for an unknown rate / no bands,
    /// -10 - i for an unstable band i) and the shorts: band count, per stage b0 b1 b2 a1 a2 as int32 high short
    /// first, then the master gain (Q26) the same way.
    /// </summary>
    public static (int Code, short[]? Shorts) Coefficients(double fs, IReadOnlyList<(double Hz, double Gain, double Width)> bands, double masterGain)
    {
        if (!LibraryRates.Contains(fs) || bands.Count == 0) return (-1, null);
        var n = bands.Count;
        var tables = new Tables(fs);
        var coef = new List<double[]>();
        var resp = new List<Response>();
        var recs = new List<(int Index, double Gain)>();
        for (var i = 0; i < n; i++)
        {
            var (hz, gainDB, width) = bands[i];
            var q = hz / width;
            var w0 = hz * TwoPi / fs;
            var a = Math.Sqrt(Math.Pow(10.0, gainDB / 20.0));
            var s = Math.Sin(w0);
            var c = Math.Cos(w0);
            var alpha = s / (q + q);
            var d1 = alpha / a;
            var den = d1 + 1.0;
            var b0 = (alpha * a + 1.0) / den;
            var b2 = (1.0 - alpha * a) / den;
            var a1 = c * -2.0 / den;
            var a2 = (1.0 - d1) / den;
            if (LargestPole(a1, a2) > 1.0) return (-10 - i, null);
            coef.Add([b0, a1, b2, a1, a2]);
            recs.Add((i, gainDB));
            resp.Add(ResponseOf(coef[^1], tables));
        }
        var prod = resp[0];
        for (var k = 1; k < n; k++) prod = Multiply(prod, resp[k]);
        var pk = Peak(prod, fs);
        var peakDB = Math.Log10(pk) * 20.0;
        var scale = pk < 4.0 ? 1.0 : pk * 0.25;
        var order = SortedOrder(recs);
        var sresp = order.Select(i => resp[i]).ToList();
        var scoef = order.Select(i => coef[i]).ToList();

        var output = new List<double[]>();
        var m = NumeratorMax(scoef[0]);
        var d = scale * m * Headroom;
        var inv = 1.0 / d;
        if (inv * Peak(sresp[0], fs) > 4.0)
        {
            m = m < 1.0 ? 1.0 : m;
            d = m * scale * Headroom;
            inv = 1.0 / d;
        }
        output.Add(Quantize(scoef[0], d));
        var cum = 1.0 * m;
        prod = sresp[0];
        for (var k = 1; k < n; k++)
        {
            m = NumeratorMax(scoef[k]);
            prod = Multiply(prod, sresp[k]);
            var prev = inv;
            inv = prev * (1.0 / m);
            if (inv * Peak(prod, fs) > 4.0)
            {
                m = m < 1.0 ? 1.0 : m;
                inv = prev * (1.0 / m);
            }
            output.Add(Quantize(scoef[k], m));
            cum *= m;
        }

        // change_rescale_cofe, mode 1.
        var lin = Math.Pow(10.0, masterGain / 20.0);
        double top;
        if (pk <= 8.0)
        {
            var room = RoomDB - peakDB;
            if (room < masterGain) lin = Math.Pow(10.0, room / 20.0);
            top = pk;
        }
        else
        {
            if (masterGain > 0) lin = 1.0;
            top = 8.0;
        }
        var gain = Math.Floor(Clamp(lin * (cum * scale / pk * top * Headroom) * 262144.0 + 0.5)) * Math.Pow(2.0, -18.0);

        var shorts = new short[3 + 10 * n];
        shorts[0] = (short)n;
        double[] scales = [2147483648.0, 1073741824.0, 2147483648.0, 1073741824.0, 2147483648.0];
        for (var i = 0; i < output.Count; i++)
            for (var k = 0; k < 5; k++) Put(shorts, 1 + 10 * i + 2 * k, unchecked((int)(long)(output[i][k] * scales[k])));
        Put(shorts, 1 + 10 * n, unchecked((int)(long)(gain * 67108864.0)));
        return (0, shorts);
    }

    private sealed class Response(double[] re, double[] im)
    {
        public readonly double[] Re = re;
        public readonly double[] Im = im;
    }

    /// <summary>calc_z: z^-1 and z^-2 at each whole hertz below fs/2, as libc++'s exp(k log z).</summary>
    private sealed class Tables
    {
        public readonly int N;
        public readonly double[] R1, I1, R2, I2;

        public Tables(double fs)
        {
            N = (int)fs / 2;
            R1 = new double[N]; I1 = new double[N]; R2 = new double[N]; I2 = new double[N];
            for (var f = 0; f < N; f++)
            {
                var w = f * TwoPi / fs;
                var zr = w == 0.0 ? 1.0 : Math.Cos(w);
                var zi = w == 0.0 ? 0.0 : Math.Sin(w);
                var lg = Math.Log(double.Hypot(zr, zi));
                var th = Math.Atan2(zi, zr);
                foreach (var k in (double[])[-1.0, -2.0])
                {
                    var re = k * lg - 0.0 * th;
                    var im = 0.0 * lg + k * th;
                    var e = Math.Exp(re);
                    var tr = im == 0.0 ? e : e * Math.Cos(im);
                    var ti = im == 0.0 ? im : e * Math.Sin(im);
                    if (k == -1.0) { R1[f] = tr; I1[f] = ti; } else { R2[f] = tr; I2[f] = ti; }
                }
            }
        }
    }

    private static Response ResponseOf(double[] c, Tables t)
    {
        double b0 = c[0], b1 = c[1], b2 = c[2], a1 = c[3], a2 = c[4];
        var re = new double[t.N];
        var im = new double[t.N];
        for (var f = 0; f < t.N; f++)
        {
            double r1 = t.R1[f], i1 = t.I1[f], r2 = t.R2[f], i2 = t.I2[f];
            var nr = b2 * r2 + (b1 * r1 + b0);
            var ni = b1 * i1 + b2 * i2;
            var dr = a2 * r2 + (a1 * r1 + 1.0);
            var di = a1 * i1 + a2 * i2;
            var den = dr * dr + di * di;
            re[f] = (nr * dr + ni * di) / den;
            im[f] = (dr * ni - nr * di) / den;
        }
        return new Response(re, im);
    }

    private static Response Multiply(Response p, Response b)
    {
        var n = p.Re.Length;
        var re = new double[n];
        var im = new double[n];
        for (var f = 0; f < n; f++)
        {
            re[f] = b.Re[f] * p.Re[f] + -(b.Im[f] * p.Im[f]);
            im[f] = b.Im[f] * p.Re[f] + b.Re[f] * p.Im[f];
        }
        return new Response(re, im);
    }

    private static double Peak(Response r, double fs)
    {
        var best = 0.0;
        var half = fs * 0.5;
        for (var f = 0; half > f; f++)
        {
            var m = Math.Abs(Math.Sqrt(r.Re[f] * r.Re[f] + r.Im[f] * r.Im[f]));
            if (m > best) best = m;
        }
        return best;
    }

    private static double LargestPole(double a1, double a2)
    {
        var disc = a1 * a1 + a2 * -4.0;
        if (disc < 0)
        {
            var im = Math.Sqrt(-disc);
            var re = a1 * -0.5;
            return Math.Max(
                Math.Abs(Math.Sqrt(re * re + im * -0.5 * (im * -0.5))),
                Math.Abs(Math.Sqrt(re * re + im * 0.5 * (im * 0.5))));
        }
        var sd = Math.Abs(Math.Sqrt(disc));
        var r1 = (-1.0 * a1 + -sd) * 0.5;
        var r2 = (-1.0 * a1 + sd) * 0.5;
        return Math.Max(Math.Abs(Math.Sqrt(r1 * r1 + 0.0)), Math.Abs(Math.Sqrt(r2 * r2 + 0.0)));
    }

    private static double NumeratorMax(double[] c)
    {
        var m = Math.Abs(c[0]) > Math.Abs(c[1] * 0.5) ? Math.Abs(c[0]) : Math.Abs(c[1] * 0.5);
        return m > Math.Abs(c[2]) ? m : Math.Abs(c[2]);
    }

    private static double[] Quantize(double[] c, double d) =>
    [
        Math.Floor(Clamp(c[0] / d * Q23 + 0.5)) / Q23,
        Math.Floor(Clamp(c[1] / d * Q22 + 0.5)) / Q22,
        Math.Floor(Clamp(c[2] / d * Q23 + 0.5)) / Q23,
        Math.Floor(Clamp(c[3] * Q22 + 0.5)) / Q22,
        Math.Floor(Clamp(c[4] * Q23 + 0.5)) / Q23,
    ];

    private static double Clamp(double v)
    {
        if (!(v > ClampLow)) return ClampLow;
        if (!(v < ClampHigh)) return ClampHigh;
        return v;
    }

    private static void Put(short[] o, int at, int v)
    {
        o[at] = unchecked((short)((uint)v >> 16));
        o[at + 1] = unchecked((short)v);
    }

    /// <summary>
    /// The band order: by gain, highest first, as Android's qsort leaves them with the library's (non-strict)
    /// comparator; equal gains by index.
    /// </summary>
    private static List<int> SortedOrder(List<(int Index, double Gain)> recs)
    {
        var a = recs.ToList();
        BionicSort.Sort(a, (x, y) => (int)(y.Gain - x.Gain));
        var n = a.Count;
        var groups = new int[16];
        var g = 0;
        for (var j = 0; j < n; j++)
        {
            groups[g] += 1;
            if (j + 1 >= n || a[j].Gain != a[j + 1].Gain) g += 1;
            if (g >= groups.Length) break;
        }
        var pos = 0;
        foreach (var c in groups)
        {
            if (c >= 2)
            {
                var part = a.GetRange(pos, c);
                BionicSort.Sort(part, (x, y) => x.Index - y.Index);
                for (var k = 0; k < c; k++) a[pos + k] = part[k];
                pos += c;
            }
            else if (c == 1)
            {
                pos += 1;
            }
        }
        return a.Select(x => x.Index).ToList();
    }
}

/// <summary>Android's qsort for short arrays (bionic). The order matters because the library's comparator is not strict.</summary>
internal static class BionicSort
{
    public static void Sort<T>(List<T> a, Func<T, T, int> cmp)
    {
        var n = a.Count;
        if (n < 2) return;
        if (n >= 64) throw new ArgumentException("only short arrays");
        var depth = 2 * BitOperations.Log2((uint)(n | 1));
        Quicksort(a, 0, n, default, false, depth, cmp);
    }

    private static void Swap<T>(List<T> a, int i, int j) => (a[i], a[j]) = (a[j], a[i]);

    private static void Quicksort<T>(List<T> a, int start, int length, T? firstAncestor, bool hasFirstAncestor, int depth, Func<T, T, int> cmp)
    {
        var lo = start;
        var n = length;
        var ancestor = firstAncestor;
        var hasAncestor = hasFirstAncestor;
        var limit = depth;
        while (n > 1)
        {
            if (limit == 0)
            {
                Heapsort(a, lo, n, cmp);
                return;
            }
            int piv;
            if (n < 8)
            {
                piv = 0;
            }
            else
            {
                var e = n / 8;
                var x = cmp(a[lo], a[lo + 4 * e]) < 0;
                var y = cmp(a[lo], a[lo + 7 * e]) < 0;
                piv = x != y ? 0 : (cmp(a[lo + 4 * e], a[lo + 7 * e]) < 0) != x ? 7 * e : 4 * e;
            }
            limit -= 1;
            if (hasAncestor && cmp(ancestor!, a[lo + piv]) >= 0)
            {
                Swap(a, lo, lo + piv);
                var cnt = 0;
                for (var j = 1; j < n; j++)
                {
                    var le = cmp(a[lo], a[lo + j]) >= 0;
                    Swap(a, lo + 1 + cnt, lo + j);
                    if (le) cnt += 1;
                }
                Swap(a, lo, lo + cnt);
                lo += cnt + 1;
                n -= cnt + 1;
                ancestor = default;
                hasAncestor = false;
                continue;
            }
            Swap(a, lo, lo + piv);
            var count = 0;
            for (var j = 1; j < n; j++)
            {
                var lt = cmp(a[lo + j], a[lo]) < 0;
                Swap(a, lo + 1 + count, lo + j);
                if (lt) count += 1;
            }
            Swap(a, lo, lo + count);
            if (n == 2) return;
            Quicksort(a, lo, count, ancestor, hasAncestor, limit, cmp);
            ancestor = a[lo + count];
            hasAncestor = true;
            lo += count + 1;
            n -= count + 1;
        }
    }

    private static void Heapsort<T>(List<T> a, int lo, int length, Func<T, T, int> cmp)
    {
        var n = length;
        var node = n / 2;
        while (true)
        {
            if (node > 0)
            {
                node -= 1;
            }
            else
            {
                n -= 1;
                Swap(a, lo, lo + n);
            }
            var cur = node;
            while (true)
            {
                var child = 2 * cur + 1;
                if (child >= n) break;
                if (child + 1 < n && cmp(a[lo + child], a[lo + child + 1]) < 0) child += 1;
                if (cmp(a[lo + cur], a[lo + child]) >= 0) break;
                Swap(a, lo + cur, lo + child);
                cur = child;
            }
            if (n <= 1) return;
        }
    }
}
