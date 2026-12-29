using System.Buffers.Binary;
using System.Security.Cryptography;

namespace Wheel.Core;

[Flags]
public enum Status : byte { Device = 1, Telemetry = 2, Driving = 4, Rearm = 8, Linked = 16, CabKeys = 32, KeyBlocked = 64 }

public enum CabView : byte { None, Left, Ahead, Right, LeftFront, Middle, RightFront }

// The values are deliberately limited to Enter and the six in-cab positions.
public readonly record struct CabKeys(bool Enter, CabView View)
{
    public static bool TryDecode(byte mode,out CabKeys keys)
    {
        keys=default;
        if (mode==0) return true;
        if ((mode&1)==0 || (mode>>2)>(byte)CabView.RightFront) return false;
        keys=new((mode&2)!=0,(CabView)(mode>>2));
        return true;
    }
}

public readonly record struct InputFrame(ushort Sequence, uint Session, bool Drive, short Steering,
    byte Throttle, byte Brake, sbyte Pan, sbyte Tilt, uint Buttons, byte CenterEvent, byte ArmEvent, CabKeys Keys=default)
{
    public static bool TryRead(ReadOnlySpan<byte> b, out InputFrame frame)
    {
        frame = default;
        if (b.Length != Wire.Length || b[0] != 0x51 || !CabKeys.TryDecode(b[1],out var keys)) return false;
        frame = new(
            BinaryPrimitives.ReadUInt16LittleEndian(b[2..]),
            BinaryPrimitives.ReadUInt32LittleEndian(b[4..]), (b[1]&1)!=0,
            BinaryPrimitives.ReadInt16LittleEndian(b[8..]), b[10], b[11],
            unchecked((sbyte)b[12]), unchecked((sbyte)b[13]),
            BinaryPrimitives.ReadUInt32LittleEndian(b[14..]), b[18], b[19],keys);
        return true;
    }

    public bool IsNeutral => Steering == 0 && Throttle == 0 && Brake == 0 && Pan == 0 && Tilt == 0 && Buttons == 0 && Keys==default;
}

// X, Y, Z and Rx, Ry. Reserved button 32 resets the in-cab view.
public readonly record struct Output(int X, int Y, int Z, int Rx, int Ry, uint Buttons)
{
    public const int Center = 16384;
    public const int Max = 32768;
    public static Output Idle => new(Center, 1, 1, Center, Center, 0);
    private static int Axis(float signed) => Math.Clamp(Center + (int)MathF.Round(signed * Center), 1, Max);
    private static int Pedal(byte value) => 1 + (value * (Max - 1) + 127) / 255;
    public static Output From(InputFrame f, bool centerView) => new(
        Axis(f.Steering / 32767f), Pedal(f.Throttle), Pedal(f.Brake),
        Axis(f.Pan / 127f), Axis(f.Tilt / 127f),
        (f.Buttons & 0x7fffffffu) | (centerView ? 0x80000000u : 0u));
}

public readonly record struct Truck(bool Live, ushort SpeedTenths, sbyte Gear, byte Lamps,
    float Heading, float Pitch, bool HeadValid, byte Bump, byte Impact, byte BumpId, byte ImpactId);

public static class Wire
{
    public const int Length = 20;
    public const int DatagramLength = Length + 32;
    public const int Port = 42730;
    public static readonly Guid Service = new("691e4200-7c83-4999-9090-18d137e11001");
    public static readonly Guid Controls = new("691e4201-7c83-4999-9090-18d137e11001");
    public static readonly Guid Dashboard = new("691e4202-7c83-4999-9090-18d137e11001");

    public static byte[] Feedback(Status status, ushort sequence, uint session, Truck t)
    {
        byte[] b = new byte[Length];
        b[0] = 0x52;
        b[1] = (byte)(status | (t.Live ? Status.Telemetry : 0));
        BinaryPrimitives.WriteUInt16LittleEndian(b.AsSpan(2), sequence);
        BinaryPrimitives.WriteUInt32LittleEndian(b.AsSpan(4), session);
        if (!t.Live) return b;
        BinaryPrimitives.WriteUInt16LittleEndian(b.AsSpan(8), t.SpeedTenths);
        b[10] = unchecked((byte)t.Gear);
        b[11] = t.Lamps;
        b[12] = t.Bump;
        b[13] = t.Impact;
        b[14] = t.BumpId;
        b[15] = t.ImpactId;
        static short Angle(float a) => (short)Math.Clamp(MathF.Round(a * 100), -18000, 18000);
        BinaryPrimitives.WriteInt16LittleEndian(b.AsSpan(16), t.HeadValid ? Angle(t.Heading) : short.MinValue);
        BinaryPrimitives.WriteInt16LittleEndian(b.AsSpan(18), t.HeadValid ? Angle(t.Pitch) : short.MinValue);
        return b;
    }

    // Wi-Fi signs the complete record for UDP and TCP. BLE uses encrypted GATT characteristics.
    public static byte[] Sign(ReadOnlySpan<byte> frame, byte[] key)
    {
        if (frame.Length != Length) throw new ArgumentException("Incorrect frame length");
        byte[] packet = new byte[DatagramLength];
        frame.CopyTo(packet);
        HMACSHA256.HashData(key, frame, packet.AsSpan(Length));
        return packet;
    }

    public static bool Authenticate(ReadOnlySpan<byte> packet, byte[] key)
    {
        if (packet.Length != DatagramLength) return false;
        Span<byte> tag = stackalloc byte[32];
        HMACSHA256.HashData(key, packet[..Length], tag);
        return CryptographicOperations.FixedTimeEquals(tag, packet[Length..]);
    }
}
