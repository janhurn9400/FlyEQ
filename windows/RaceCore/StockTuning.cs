// Factory tuning and the fit on top of it. Mirror of android/race StockTuning.kt and RaceKit/StockTuning.swift.

namespace FlyEQ.Race;

/// <summary>
/// A preset's factory tuning as the buds store it (NVKEY <c>0xE410 + preset</c>, read with <c>0x0A00</c>): a cascade of
/// biquads per sample rate plus a master gain, in the same block format as <c>0x0E03</c>. See docs/protocol.md,
/// "Factory tuning".
/// </summary>
public sealed record StockCurve(IReadOnlyList<StockCurve.Stage> Stages, double Gain, double SampleRate)
{
    public sealed record Stage(double B0, double B1, double B2, double A1, double A2);

    public const int NvkeyBase = 0xE410;

    /// <summary>Old layout (AB155x/1562, Airoha SDK <c>PeqStageReadAudiPath</c>): audio path key pointing at the group list.</summary>
    public const int OldAudioPathKey = 0xF233;

    public bool Equals(StockCurve? o) => o is not null && o.Gain == Gain && o.SampleRate == SampleRate && o.Stages.SequenceEqual(Stages);
    public override int GetHashCode() => HashCode.Combine(Gain, SampleRate, Stages.Count);

    /// <summary>
    /// The stages read back as peaking bands (frequency exact from the denominator; gain and Q are estimates).
    /// A start for <see cref="PEQFit"/>. Stages that cannot be read as a peaking band are left out.
    /// </summary>
    public List<PEQBand> PeakingEstimate
    {
        get
        {
            var o = new List<PEQBand>();
            foreach (var st in Stages)
            {
                if (Math.Abs(st.A1) <= 1e-9 || Math.Abs(1 + st.A2) <= 1e-9) continue;
                var m = st.B1 / st.A1;
                var b0 = st.B0 * m;
                var b2 = st.B2 * m;
                var d = 2 / (1 + st.A2);
                var alphaOverA = d - 1;
                var w0 = Math.Acos(Math.Clamp(-st.A1 * d / 2, -1.0, 1.0));
                var alphaTimesA = (b0 - b2) * d / 2;
                if (alphaOverA <= 0 || alphaTimesA <= 0) continue;
                var a = Math.Sqrt(alphaTimesA / alphaOverA);
                var alpha = Math.Sqrt(alphaTimesA * alphaOverA);
                var band = new PEQBand(w0 * SampleRate / (2 * Math.PI), 40 * Math.Log10(a), Math.Sin(w0) / (2 * alpha));
                if (double.IsFinite(band.Frequency) && double.IsFinite(band.Gain) && double.IsFinite(band.Q)) o.Add(band.Clamped);
            }
            return o;
        }
    }

    /// <summary>
    /// Identifies this tuning in shared presets: FNV-1a 32 over the sample rate (u32 LE), the stage count (u8), each
    /// stage's b0 b1 b2 a1 a2 as stored (i32 LE: b0, b2, a2 × 2³¹; b1, a1 × 2³⁰) and the master gain (i32 LE, × 2²⁶).
    /// </summary>
    public long Fingerprint
    {
        get
        {
            var h = 0x811C9DC5L;
            void Add(int x) => h = ((h ^ (x & 0xFF)) * 0x01000193L) & 0xFFFFFFFFL;
            void I32(double v) { var x = unchecked((int)JavaRound(v)); for (var k = 0; k < 4; k++) Add(x >> (8 * k)); }
            var rate = unchecked((int)JavaRound(SampleRate));
            for (var k = 0; k < 4; k++) Add(rate >> (8 * k));
            Add(Stages.Count);
            foreach (var st in Stages)
            {
                I32(st.B0 * 2147483648.0); I32(st.B1 * 1073741824.0); I32(st.B2 * 2147483648.0);
                I32(st.A1 * 1073741824.0); I32(st.A2 * 2147483648.0);
            }
            I32(Gain * 67108864.0);
            return h;
        }
    }

    /// <summary>Java's Math.round: floor(x + 0.5).</summary>
    private static long JavaRound(double v) => (long)Math.Floor(v + 0.5);

    /// <summary>Magnitude response in dB (master gain included).</summary>
    public double[] ResponseDB(double[] frequencies)
    {
        var o = new double[frequencies.Length];
        for (var i = 0; i < frequencies.Length; i++)
        {
            var w = 2 * Math.PI * frequencies[i] / SampleRate;
            double c1 = Math.Cos(w), s1 = Math.Sin(w), c2 = Math.Cos(2 * w), s2 = Math.Sin(2 * w);
            var db = 20 * Math.Log10(Gain);
            foreach (var st in Stages)
            {
                var nr = st.B0 + st.B1 * c1 + st.B2 * c2;
                var ni = -(st.B1 * s1 + st.B2 * s2);
                var dr = 1 + st.A1 * c1 + st.A2 * c2;
                var di = -(st.A1 * s1 + st.A2 * s2);
                db += 10 * Math.Log10((nr * nr + ni * ni) / (dr * dr + di * di));
            }
            o[i] = db;
        }
        return o;
    }

    /// <summary>
    /// The group list key from <c>0xF233</c>: <c>count u16 | (type u16 | key u16)…</c>, the entry with type 0 (A2DP); the
    /// SDK falls back to <c>0xF234</c> when there is none or the key is empty. Null when malformed.
    /// </summary>
    public static int? OldLayoutGroupList(byte[] d)
    {
        if (d.Length == 0 || d.All(b => b == 0)) return 0xF234;
        if (d.Length < 2) return null;
        var n = d.U16(0);
        if (d.Length < 2 + 4 * n) return null;
        for (var i = 0; i < n; i++)
        {
            var o = 2 + 4 * i;
            if (d.U16(o) == 0) return d.U16(o + 2);
        }
        return 0xF234;
    }

    /// <summary>Parses an NVKEY value (without the 2 length bytes): <c>block count u16 | 00 00 | blocks</c>. 48 kHz block first.</summary>
    public static StockCurve? Parse(byte[] v)
    {
        int? U16(int at) => at + 1 < v.Length ? v.U16(at) : null;
        if (U16(0) is not { } count) return null;
        if (count < 1 || count > 8 || v.Length < 4 || v[2] != 0 || v[3] != 0) return null;
        var off = 4;
        var blocks = new List<(int Rate, short[] Shorts)>();
        for (var c = 0; c < count; c++)
        {
            if (U16(off) is not { } rate || U16(off + 2) is not { } n) return null;
            if (off + 4 + 2 * n > v.Length) return null;
            off += 4;
            var s = new short[n];
            for (var i = 0; i < n; i++) s[i] = unchecked((short)v.U16(off + 2 * i));
            blocks.Add((rate, s));
            off += 2 * n;
        }
        var block = blocks.FirstOrDefault(b => b.Rate == 2);
        if (block.Shorts == null) block = blocks[0];
        var fsEntry = AirohaPEQ.RateIDs.FirstOrDefault(e => e.Value == block.Rate);
        if (fsEntry.Key == 0) return null;
        var fs = fsEntry.Key;
        var sh = block.Shorts;
        if (sh.Length == 0) return null;
        int bands = sh[0];
        if (bands < 1 || bands > 20 || sh.Length != 3 + 10 * bands) return null;
        double I32(int at) => ((sh[at] & 0xFFFF) << 16) | (sh[at + 1] & 0xFFFF);
        var stages = Enumerable.Range(0, bands).Select(i =>
        {
            var b = 1 + 10 * i;
            return new Stage(I32(b) / 2147483648.0, I32(b + 2) / 1073741824.0, I32(b + 4) / 2147483648.0,
                I32(b + 6) / 1073741824.0, I32(b + 8) / 2147483648.0);
        }).ToList();
        var gain = I32(1 + 10 * bands) / 67108864.0;
        if (gain <= 0) return null;
        return new StockCurve(stages, gain, fs);
    }
}

/// <summary>
/// Fits a target magnitude curve with peaking bands inside the chip's limits (Levenberg–Marquardt on a log frequency
/// grid). Used to send "factory tuning + user curve" through <c>0x0E03</c>, which takes at most 10 bands.
/// </summary>
public static class PEQFit
{
    /// <summary>20 Hz … 20 kHz, log spaced.</summary>
    public static readonly double[] Grid = Enumerable.Range(0, 96).Select(i => 20 * Math.Pow(1000.0, i / 95.0)).ToArray();

    /// <summary>Factory tuning plus the user's bands, as at most maxBands peaking bands. Several starts, best fit wins.</summary>
    public static List<PEQBand> Tuned(StockCurve @base, IReadOnlyList<PEQBand> user, IReadOnlyList<PEQBand>? warmStart = null, int maxBands = AirohaPEQ.MaxBands)
    {
        var target = TargetDB(@base, user);
        var starts = new List<IReadOnlyList<PEQBand>?> { null };
        if (warmStart != null && warmStart.Count == maxBands) starts.Add(warmStart);
        var stock = @base.PeakingEstimate.Take(maxBands).ToList();
        if (stock.Count > 0)
        {
            // Free bands start flat, spread over the octaves the stock stages leave out.
            var k = 0;
            while (stock.Count < maxBands)
            {
                stock.Add(new PEQBand(30 * Math.Pow(600.0, (double)(k % maxBands) / (maxBands - 1)), 0.0, 1.0));
                k++;
            }
            starts.Add(stock);
        }
        return starts.Select(s => Fit(target, maxBands, s, s == null ? 60 : 120)).MinBy(b => RmsError(b, target))!;
    }

    /// <summary>Absolute target level in dB on <see cref="Grid"/>: factory tuning (incl. master gain) plus the user's bands.</summary>
    public static double[] TargetDB(StockCurve? @base, IReadOnlyList<PEQBand> user)
    {
        var userDB = AirohaPEQ.ResponseDB(user, Grid);
        if (@base == null) return userDB;
        var b = @base.ResponseDB(Grid);
        return Grid.Select((_, i) => b[i] + userDB[i]).ToArray();
    }

    /// <summary>
    /// Master gain (dB, within the master range) that makes the bands play at the level of targetDB: without it a
    /// custom EQ sounds louder than its base (the library picks about +2 dB, the presets sit at −4…0 dB).
    /// </summary>
    public static double LevelMatchedMaster(IReadOnlyList<PEQBand> bands, double[] targetDB)
    {
        if (targetDB.Length != Grid.Length) return 0.0;
        byte[] payload;
        try { payload = AirohaPEQ.RealtimePayload(bands, 0.0); } catch (PEQException) { return 0.0; }
        var sent = StockCurve.Parse(payload[1..]);
        if (sent == null) return 0.0;
        var sentDB = sent.ResponseDB(Grid);
        // Compare where the ear is most sensitive to level: 100 Hz … 10 kHz.
        var diffs = Enumerable.Range(0, Grid.Length).Where(i => Grid[i] >= 100.0 && Grid[i] <= 10000.0).Select(i => sentDB[i] - targetDB[i]).ToList();
        var excess = diffs.Sum() / Math.Max(diffs.Count, 1);
        var master = PEQSlots.RoundHalfAway(-excess * 100) / 100;
        return Math.Clamp(master, AirohaPEQ.MasterMin, AirohaPEQ.MasterMax);
    }

    /// <summary>Best fit of target (dB on <see cref="Grid"/>, any constant offset ignored) with n peaking filters.</summary>
    public static List<PEQBand> Fit(double[] target, int n, IReadOnlyList<PEQBand>? start = null, int iterations = 60)
    {
        if (target.Length != Grid.Length) throw new ArgumentException("target must be on the grid");
        var weights = Grid.Select(f => f > 16000 ? 0.3 : 1.0).ToArray();
        var p = new double[3 * n + 1];
        if (start != null && start.Count == n)
        {
            for (var i = 0; i < n; i++) { p[3 * i] = Math.Log10(start[i].Frequency); p[3 * i + 1] = start[i].Gain; p[3 * i + 2] = Math.Log10(start[i].Q); }
        }
        else
        {
            for (var k2 = 0; k2 < n; k2++) p[3 * k2] = Math.Log10(30 * Math.Pow(600.0, (double)k2 / Math.Max(n - 1, 1)));
        }
        p[3 * n] = target.Average();
        p = Clamp(p);

        var k = Grid.Length;
        var m = p.Length;
        var perBand = Enumerable.Range(0, n).Select(i => BandDB(p, i)).ToArray();
        double[] ResidualOf(double[][] bands, double offset)
        {
            var r = new double[k];
            for (var f = 0; f < k; f++)
            {
                var s = offset;
                foreach (var b in bands) s += b[f];
                r[f] = (s - target[f]) * weights[f];
            }
            return r;
        }
        var r = ResidualOf(perBand, p[m - 1]);
        var err = r.Sum(x => x * x);
        var lambda = 1e-2;
        for (var it = 0; it < iterations; it++)
        {
            // Jacobian: a band parameter only changes that band's curve; the offset shifts everything.
            var jac = new double[m][];
            for (var j = 0; j < m - 1; j++)
            {
                var q = (double[])p.Clone();
                q[j] += 1e-4;
                var band = j / 3;
                var changed = BandDB(q, band);
                jac[j] = new double[k];
                for (var f = 0; f < k; f++) jac[j][f] = (changed[f] - perBand[band][f]) / 1e-4 * weights[f];
            }
            jac[m - 1] = (double[])weights.Clone();
            var jtj = new double[m][];
            for (var a = 0; a < m; a++) jtj[a] = new double[m];
            var jtr = new double[m];
            for (var a = 0; a < m; a++)
            {
                for (var b = a; b < m; b++)
                {
                    var s = 0.0;
                    for (var f = 0; f < k; f++) s += jac[a][f] * jac[b][f];
                    jtj[a][b] = s;
                    jtj[b][a] = s;
                }
                var s2 = 0.0;
                for (var f = 0; f < k; f++) s2 += jac[a][f] * r[f];
                jtr[a] = s2;
            }
            var improved = false;
            while (lambda < 1e8)
            {
                var a = jtj.Select(row => (double[])row.Clone()).ToArray();
                for (var i = 0; i < m; i++) a[i][i] *= 1 + lambda;
                var step = Solve(a, jtr.Select(x => -x).ToArray());
                var q = Clamp(Enumerable.Range(0, m).Select(i => p[i] + step[i]).ToArray());
                var qBands = Enumerable.Range(0, n).Select(i => BandDB(q, i)).ToArray();
                var rq = ResidualOf(qBands, q[m - 1]);
                var eq = rq.Sum(x => x * x);
                if (eq < err)
                {
                    var gain = (err - eq) / Math.Max(err, 1e-12);
                    p = q; perBand = qBands; r = rq; err = eq; lambda /= 3;
                    improved = gain > 1e-5;
                    break;
                }
                lambda *= 4;
            }
            if (!improved || err < 1e-6) return Finish(p, n);
        }
        return Finish(p, n);
    }

    private static List<PEQBand> Finish(double[] p, int n) => Enumerable.Range(0, n).Select(i => new PEQBand(
        PEQSlots.RoundHalfAway(Math.Pow(10.0, p[3 * i]) * 10) / 10,
        PEQSlots.RoundHalfAway(p[3 * i + 1] * 100) / 100,
        PEQSlots.RoundHalfAway(Math.Pow(10.0, p[3 * i + 2]) * 1000) / 1000).Clamped).ToList();

    /// <summary>Root-mean-square deviation in dB between a fit and its target (constant offset removed).</summary>
    public static double RmsError(IReadOnlyList<PEQBand> bands, double[] target)
    {
        var model = AirohaPEQ.ResponseDB(bands, Grid);
        var diff = model.Select((v, i) => v - target[i]).ToArray();
        var mean = diff.Average();
        return Math.Sqrt(diff.Sum(x => (x - mean) * (x - mean)) / diff.Length);
    }

    private static double[] Clamp(double[] p)
    {
        var o = (double[])p.Clone();
        var n = (p.Length - 1) / 3;
        double fLo = Math.Log10(AirohaPEQ.FrequencyMin), fHi = Math.Log10(AirohaPEQ.FrequencyMax);
        double qLo = Math.Log10(AirohaPEQ.QMin), qHi = Math.Log10(AirohaPEQ.QMax);
        for (var i = 0; i < n; i++)
        {
            o[3 * i] = Math.Clamp(o[3 * i], fLo, fHi);
            o[3 * i + 1] = Math.Clamp(o[3 * i + 1], AirohaPEQ.GainMin, AirohaPEQ.GainMax);
            o[3 * i + 2] = Math.Clamp(o[3 * i + 2], qLo, qHi);
        }
        return o;
    }

    private static readonly double[][] Trig = Grid.Select(f =>
    {
        var w = 2 * Math.PI * f / 48000;
        return new[] { Math.Cos(w), Math.Sin(w), Math.Cos(2 * w), Math.Sin(2 * w) };
    }).ToArray();

    /// <summary>dB response on <see cref="Grid"/> of band i in parameter vector p (RBJ peaking, 48 kHz).</summary>
    private static double[] BandDB(double[] p, int i)
    {
        double f0 = Math.Pow(10.0, p[3 * i]), g = p[3 * i + 1], q = Math.Pow(10.0, p[3 * i + 2]);
        var a = Math.Pow(10.0, g / 40);
        var w0 = 2 * Math.PI * f0 / 48000;
        var alpha = Math.Sin(w0) / (2 * q);
        var c = Math.Cos(w0);
        double b0 = 1 + alpha * a, b2 = 1 - alpha * a, a0 = 1 + alpha / a, a2 = 1 - alpha / a;
        var o = new double[Trig.Length];
        for (var j = 0; j < Trig.Length; j++)
        {
            var t = Trig[j];
            var nr = b0 - 2 * c * t[0] + b2 * t[2];
            var ni = 2 * c * t[1] - b2 * t[3];
            var dr = a0 - 2 * c * t[0] + a2 * t[2];
            var di = 2 * c * t[1] - a2 * t[3];
            o[j] = 10 * Math.Log10((nr * nr + ni * ni) / (dr * dr + di * di));
        }
        return o;
    }

    /// <summary>Gaussian elimination with partial pivoting.</summary>
    private static double[] Solve(double[][] a, double[] b)
    {
        var n = b.Length;
        var m = a.Select(row => (double[])row.Clone()).ToArray();
        var v = (double[])b.Clone();
        for (var c = 0; c < n; c++)
        {
            var piv = c;
            for (var r = c + 1; r < n; r++) if (Math.Abs(m[r][c]) > Math.Abs(m[piv][c])) piv = r;
            (m[c], m[piv]) = (m[piv], m[c]);
            (v[c], v[piv]) = (v[piv], v[c]);
            if (Math.Abs(m[c][c]) <= 1e-12) continue;
            for (var r = c + 1; r < n; r++)
            {
                if (m[r][c] == 0.0) continue;
                var f = m[r][c] / m[c][c];
                for (var kk = c; kk < n; kk++) m[r][kk] -= f * m[c][kk];
                v[r] -= f * v[c];
            }
        }
        var x = new double[n];
        for (var i = n - 1; i >= 0; i--)
        {
            if (Math.Abs(m[i][i]) <= 1e-12) continue;
            var s = v[i];
            for (var kk = i + 1; kk < n; kk++) s -= m[i][kk] * x[kk];
            x[i] = s / m[i][i];
        }
        return x;
    }
}
