// RACE framing: | 0x05 | type | length u16 LE | id u16 LE | payload |
// length = 2 + payload size. Mirror of android/race Frame.kt and RaceKit/Frame.swift, see docs/protocol.md.

using System.Text;

namespace FlyEQ.Race;

/// <summary>Byte helpers shared by the protocol code.</summary>
public static class Bytes
{
    /// <summary>Unsigned value of byte <paramref name="i"/>.</summary>
    public static int U8(this byte[] b, int i) => b[i];

    /// <summary>u16 little endian at <paramref name="i"/>.</summary>
    public static int U16(this byte[] b, int i) => b[i] | (b[i + 1] << 8);

    public static byte[] Of(params int[] v)
    {
        var o = new byte[v.Length];
        for (var i = 0; i < v.Length; i++) o[i] = (byte)v[i];
        return o;
    }

    public static byte[] Le16(int v) => [(byte)(v & 0xFF), (byte)((v >> 8) & 0xFF)];

    public static byte[] Le32(long v) => [(byte)(v & 0xFF), (byte)((v >> 8) & 0xFF), (byte)((v >> 16) & 0xFF), (byte)((v >> 24) & 0xFF)];

    public static byte[] Concat(params byte[][] parts)
    {
        var o = new byte[parts.Sum(p => p.Length)];
        var at = 0;
        foreach (var p in parts) { Buffer.BlockCopy(p, 0, o, at, p.Length); at += p.Length; }
        return o;
    }

    public static byte[] Range(this byte[] b, int from, int to) => b[from..to];

    public static bool SameAs(this byte[] a, byte[] b) => a.AsSpan().SequenceEqual(b);

    public static string Hex(this byte[] b)
    {
        var sb = new StringBuilder(b.Length * 3);
        for (var i = 0; i < b.Length; i++) { if (i > 0) sb.Append(' '); sb.Append(b[i].ToString("X2")); }
        return sb.ToString();
    }

    /// <summary>Parses hex, ignoring anything that is not a hex digit (spaces etc.). Null on an odd digit count.</summary>
    public static byte[]? FromHex(string s)
    {
        var clean = new string(s.Where(Uri.IsHexDigit).ToArray());
        if (clean.Length % 2 != 0) return null;
        return Convert.FromHexString(clean);
    }
}

public enum RaceType
{
    Command = 0x5A,
    Response = 0x5B,
    CommandNoResponse = 0x5C,
    Indication = 0x5D,
}

public static class RaceTypes
{
    public static RaceType? Of(int raw) => Enum.IsDefined(typeof(RaceType), raw) ? (RaceType)raw : null;

    public static string ShortName(this RaceType t) => t switch
    {
        RaceType.Command => "CMD",
        RaceType.Response => "RSP",
        RaceType.CommandNoResponse => "CMD_NR",
        _ => "IND",
    };
}

public sealed class RacePacket(RaceType type, int id, byte[]? payload = null) : IEquatable<RacePacket>
{
    public RaceType Type { get; } = type;
    public int Id { get; } = id;
    public byte[] Payload { get; } = payload ?? [];

    /// <summary>Full frame bytes.</summary>
    public byte[] Bytes => RaceFrame.Encode(Type, Id, Payload);

    public bool Equals(RacePacket? o) => o is not null && o.Type == Type && o.Id == Id && o.Payload.SameAs(Payload);
    public override bool Equals(object? obj) => Equals(obj as RacePacket);
    public override int GetHashCode() => HashCode.Combine(Type, Id, Payload.Length);
    public override string ToString() => $"RacePacket({Type.ShortName()} 0x{Id:X4} {Payload.Hex()})";
}

public class RaceFrameException(string message) : Exception(message);

public sealed class NotRaceException() : RaceFrameException("not a RACE frame");

public sealed class LengthMismatchException(int header, int actual) : RaceFrameException($"length {header} ≠ {actual}")
{
    public int Header { get; } = header;
    public int Actual { get; } = actual;
}

public static class RaceFrame
{
    public const int Start = 0x05;
    public const int HeaderSize = 6;

    public static byte[] Encode(RaceType type, int id, byte[]? payload = null)
    {
        payload ??= [];
        var len = 2 + payload.Length;
        if (len > 0xFFFF) throw new ArgumentException("payload too long");
        return Bytes.Concat(Bytes.Of(Start, (int)type, len & 0xFF, len >> 8, id & 0xFF, (id >> 8) & 0xFF), payload);
    }

    /// <summary>True if <paramref name="b"/> starts with a plausible RACE header.</summary>
    public static bool LooksLikeRace(byte[] b) =>
        b.Length >= HeaderSize && b[0] == Start && RaceTypes.Of(b[1]) != null && Length(b) >= 2;

    /// <summary>Decodes exactly one complete frame.</summary>
    public static RacePacket Decode(byte[] b)
    {
        if (!LooksLikeRace(b)) throw new NotRaceException();
        var type = RaceTypes.Of(b[1])!.Value;
        var len = Length(b);
        if (b.Length != 4 + len) throw new LengthMismatchException(len, b.Length - 4);
        return new RacePacket(type, b.U16(4), b[6..]);
    }

    public static RacePacket? DecodeOrNull(byte[] b)
    {
        try { return Decode(b); } catch (RaceFrameException) { return null; }
    }

    internal static int Length(byte[] b) => b.U16(2);
}

public abstract record StreamItem
{
    public sealed record Packet(RacePacket Value) : StreamItem;
    public sealed record Junk(byte[] Bytes) : StreamItem;
    public sealed record Incomplete(byte[] Bytes) : StreamItem;
}

/// <summary>
/// Reassembles RACE frames from a byte stream (RFCOMM reads, TCP, notification values): one chunk may hold several
/// frames, one frame may span several chunks.
/// </summary>
public sealed class RaceStream
{
    private byte[] _buffer = [];

    public void Reset() => _buffer = [];

    public List<StreamItem> Feed(byte[] chunk)
    {
        var o = new List<StreamItem>();
        // A fresh header while a frame is incomplete: the old one is lost.
        if (_buffer.Length > 0 && RaceFrame.LooksLikeRace(chunk))
        {
            o.Add(new StreamItem.Incomplete(_buffer));
            _buffer = [];
        }
        _buffer = Bytes.Concat(_buffer, chunk);
        while (_buffer.Length > 0)
        {
            if (_buffer[0] != RaceFrame.Start)
            {
                var next = 1;
                while (next < _buffer.Length && _buffer[next] != RaceFrame.Start) next++;
                o.Add(new StreamItem.Junk(_buffer[..next]));
                _buffer = _buffer[next..];
                continue;
            }
            if (_buffer.Length < RaceFrame.HeaderSize) break;
            var len = RaceFrame.Length(_buffer);
            if (RaceTypes.Of(_buffer[1]) == null || len < 2)
            {
                o.Add(new StreamItem.Junk(_buffer[..1]));
                _buffer = _buffer[1..];
                continue;
            }
            if (_buffer.Length < 4 + len) break;
            var frame = _buffer[..(4 + len)];
            _buffer = _buffer[(4 + len)..];
            var p = RaceFrame.DecodeOrNull(frame);
            if (p != null) o.Add(new StreamItem.Packet(p));
        }
        return o;
    }
}
