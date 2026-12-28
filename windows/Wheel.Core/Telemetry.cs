namespace Wheel.Core;

public readonly record struct Sample(long Time, uint Valid, float Speed, int Gear, byte Lamps,
    float Yaw, float Pitch, float Ax, float Ay, float Az, float Left, float Right, bool Paused);

public sealed class Telemetry
{
    private Sample previous;
    private bool live;
    private byte bump, impact, bumpId, impactId;
    private long lastBump, lastImpact;
    public Truck Update(Sample s, long now)
    {
        if (s.Paused || (s.Valid & 3) != 3 || now < s.Time || now - s.Time > 500 || !float.IsFinite(s.Speed))
        {
            live = false;
            return default;
        }
        if (live && s.Time > previous.Time && s.Time - previous.Time < 150)
        {
            var susp = Math.Max(Math.Abs(s.Left-previous.Left), Math.Abs(s.Right-previous.Right));
            var vertical = Math.Abs(s.Ay - previous.Ay);
            // A front suspension step, not a sustained steering or braking force.
            var rough = Math.Max((s.Valid & 48) == 48 ? susp * 1100 : 0,
                (s.Valid & 8) != 0 ? vertical * 2.5f : 0);
            var shock = MathF.Sqrt(s.Ax*s.Ax + s.Az*s.Az);
            if ((s.Valid & previous.Valid & 8) != 0 && shock > 12 && now-lastImpact >= 450)
            {
                impact = (byte)Math.Clamp((shock - 9) * 12, 45, 255);
                impactId++; lastImpact = now;
            }
            else if (Math.Abs(s.Speed) > 1 && rough > 12 && now-lastBump >= 140 &&
                     now-lastImpact > 250 && (s.Valid & 56) == (previous.Valid & 56))
            {
                bump = (byte)Math.Clamp(rough * 3, 24, 255);
                bumpId++; lastBump = now;
            }
        }
        previous = s; live = true;
        return new(true, (ushort)Math.Clamp(MathF.Round(Math.Abs(s.Speed) * 36), 0, 65535),
            (sbyte)Math.Clamp(s.Gear,-127,127), s.Lamps, s.Yaw, s.Pitch,
            (s.Valid & 4) != 0 && float.IsFinite(s.Yaw) && float.IsFinite(s.Pitch),
            bump, impact, bumpId, impactId);
    }
}
