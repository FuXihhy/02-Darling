using static System.Math;
namespace Darling;

internal readonly record struct Ornament(string Key, double Phase, double Duration, double Side, double Opacity, double Bed);
internal readonly record struct PoseSample(string Key, double Phase, double Duration, double Clock, Point Gaze, double Blink,
    double Breath, bool Bed, double Side, CarryPose Carry, bool Sleeping = false)
{
    public Motion Make(double coast = 0)
    {
        var m = new Motion(Key, Min(1, Phase + coast / Duration), Duration, Clock + coast, Gaze, Blink, Breath, Bed, Side,
            Carry.Grip.Y, Carry.Trail);
        if (Sleeping)
        {
            var rest = new Motion("sleepy", 2.6 / 37.4, 37.4, Clock, Gaze, 0, Breath, false, Side, 0, 0);
            rest.left = m.left; rest.right = m.right; rest.hipsY += m.hipsY; m = rest;
        }
        return m;
    }
}

// Keep a single articulated pose, including through stop → restart. Advancing
// the outgoing clock by a decelerating amount avoids freezing a fast stride.
internal sealed class PoseHandoff
{
    Motion? last, source;
    PoseSample previous, outgoing;
    long serial;
    double began, duration;
    bool lastMixed, coast;
    public bool Settling => source != null;
    public void Reset() { source = last = null; lastMixed = false; }

    public void Resume(Motion m, double now, long generation)
    {
        source = last = m; serial = generation;
        previous = outgoing = new PoseSample("", 0, 1, now, default, 0, 0, false, 1, default);
        began = now; duration = m.bed > 0 ? .52 : .32; coast = false; lastMixed = true;
    }
    static bool Nap(string key) => key is "sleepy" or "wake" or "grumpyWake";
    public Motion Sample(PoseSample input, long generation, bool animated)
    {
        double now = input.Clock;
        if (!animated) source = null;
        else if (generation != serial || input.Key != previous.Key)
        {
            bool unfinished = previous.Key != "" && (1 - previous.Phase) * previous.Duration > .025;
            source = last != null && now - previous.Clock is >= 0 and < .2 &&
                (unfinished || lastMixed || previous.Sleeping) ? last : null;
            if (source != null)
            {
                outgoing = previous;
                began = now;
                duration = input.Key is "lifted" or "land" ? .185 : source.ReleaseTime;
                coast = !lastMixed && !previous.Sleeping && previous.Key != "" && previous.Carry.Angle == 0;
            }
        }
        serial = generation;
        var m = input.Make();
        if (source != null)
        {
            double dt = Max(0, now - began);
            if (dt >= duration) source = null;
            else
            {
                double u = Min(dt, .06), weight = 1 - Motion.Smooth(dt / duration);
                var old = coast && u > 0 ? outgoing.Make(u * (1 - u / .12)) : source;
                m.Blend(old, weight);
                if (input.Carry.Angle == 0 && source.Carry.Angle != 0 && input.Key is not ("land" or "lifted"))
                    m.Carry = source.Carry with { Angle = source.Carry.Angle * weight };
                void Fade(Ornament item)
                {
                    var effect = item with { Phase = item.Phase + dt / item.Duration, Opacity = weight * item.Opacity };
                    if (effect.Opacity > .002 && effect.Phase < 1) (m.Fading ??= new()).Add(effect);
                }
                if (source.Fading != null) foreach (var item in source.Fading) Fade(item);
                if (Nap(outgoing.Key) && !Nap(input.Key) ||
                    outgoing.Key is "pat" or "shy" or "cheer" or "music" or "stars" or "butterfly" or "sneeze")
                    Fade(new(outgoing.Key, outgoing.Phase, outgoing.Duration, outgoing.Side, 1, source.bed));
            }
        }
        if (input.Carry.Angle != 0 || input.Key is "land" or "lifted") m.Carry = input.Carry;
        m.Carry.Flex(ref m.left, -1);
        m.Carry.Flex(ref m.right, 1);
        lastMixed = source != null;
        previous = input; last = m;
        return m;
    }
}
