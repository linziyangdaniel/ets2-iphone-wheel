using System.Security.Cryptography;

namespace Wheel.Core;

// One writer owns this state. Time is always a monotonic millisecond counter.
public sealed class Session
{
    public const int TimeoutMs = 300;
    public uint Token { get; private set; } = NextToken();
    public string? Peer { get; private set; }
    public InputFrame Last { get; private set; }
    public long LastAt { get; private set; }
    public bool Driving { get; private set; }
    public bool Rearm { get; private set; }
    public long Accepted { get; private set; }
    public long Missing { get; private set; }
    private byte previousArm, previousCenter;
    private long centerUntil;
    private bool prepared;

    private static uint NextToken() => (uint)RandomNumberGenerator.GetInt32(1, int.MaxValue);

    public void Reset()
    {
        Token = NextToken();
        Peer = null;
        Last = default;
        Driving = prepared = Rearm = false;
        centerUntil = LastAt = Accepted = Missing = 0;
    }

    public void Tick(long now)
    {
        if (Peer != null && now - LastAt >= TimeoutMs) Reset();
    }

    public void Stop()
    {
        Driving = prepared = false;
        Rearm = true;
        centerUntil = 0;
    }

    public bool Receive(string peer, InputFrame f, long now, bool ready)
    {
        Tick(now);
        if (f.Session != Token || (Peer != null && peer != Peer)) return false;
        if (Peer != null)
        {
            ushort advance = unchecked((ushort)(f.Sequence - Last.Sequence));
            if (advance == 0 || advance >= 32768) return false;
            Missing += advance - 1;
        }
        Peer = peer;
        LastAt = now;
        Accepted++;
        Last = f;
        if (!f.Drive)
        {
            Driving = Rearm = false;
            prepared = true;
            previousArm = f.ArmEvent;
            previousCenter = f.CenterEvent;
            centerUntil = 0;
            return true;
        }
        if (!ready || (!Driving && (!prepared || f.ArmEvent == previousArm || !f.IsNeutral)))
        {
            Stop();
            return true;
        }
        Driving = true;
        if (previousCenter != f.CenterEvent)
        {
            previousCenter = f.CenterEvent;
            centerUntil = now + 125;
        }
        return true;
    }

    public Output Current(long now)
    {
        Tick(now);
        return Driving ? Output.From(Last, now < centerUntil) : Output.Idle;
    }
    public byte[] Reply(bool ready, Truck truck, bool keyBlocked=false)
    {
        var state = Status.CabKeys | (keyBlocked ? Status.KeyBlocked : 0)
            | (ready ? Status.Device : 0) | (Driving ? Status.Driving : 0)
            | (Rearm ? Status.Rearm : 0) | (Peer != null ? Status.Linked : 0);
        return Wire.Feedback(state, Last.Sequence, Token, truck);
    }
}
