using System.Windows.Input;
using System.Windows.Interop;
using static System.Math;

namespace Darling;

// Keep separate origins for the desktop and the preview. A sweep crossing
// the two surfaces must never count as a reversal.
internal sealed class HeadStroke
{
    double? origin;
    double far, last;
    int direction;
    public void Clear() => origin = null;
    public bool Move(double x, double now, double distance)
    {
        if (origin == null || now < last || now - last > .75)
        {
            origin = far = x; last = now; direction = 0; return false;
        }
        var change = x - far;
        if (Abs(change) < 1) return false;
        last = now;
        if (direction == 0)
        {
            if (Abs(x - origin.Value) < distance * .25) return false;
            direction = Sign(x - origin.Value); far = x; return false;
        }
        if (change * direction > 0) { far = x; return false; }
        if (Abs(change) < distance * .22 || Abs(far - origin.Value) + Abs(change) < distance) return false;
        Clear(); return true;
    }
}

internal static partial class Hub
{
    static readonly HeadStroke direct = new(), inRoom = new();
    static double ignoreUntil;
    static bool Asleep => action == "sleepy" && Time - began is >= 2.6 and < 34.1;
    static bool Waking => action is "wake" or "grumpyWake" || action == "sleepy" && Time - began >= 34.1;
    static void InterruptPointer()
    {
        hoverOrigin = null; greeted = false; direct.Clear(); inRoom.Clear();
        ignoreUntil = Time + .3;
    }
    static bool CanStroke => pressed == null && !dragging && orbit == null && !pass && !Presenting &&
        ship == null && action is not ("pat" or "land" or "lifted") && Time >= ignoreUntil;

    // Receive unscaled client mouse messages before WPF coalesces move
    // events. Translate coordinates using the source HWND's current DPI.
    static nint OnPetMessage(nint hwnd, int message, nint state, nint packed, ref bool handled)
    {
        if (message == 0x200 && pet.IsVisible)
        {
            var pos = new Point((short)(packed.ToInt64() & 65535), (short)((packed.ToInt64() >> 16) & 65535));
            var source = HwndSource.FromHwnd(hwnd);
            if (source?.CompositionTarget is { } composition)
                Stroke(actor, direct, composition.TransformFromDevice.Transform(pos), (state & 0x7b) != 0 || Keyboard.Modifiers.HasFlag(ModifierKeys.Alt));
        }
        else if (message == 0x2a3) direct.Clear();
        return 0;
    }
    static void AttachPreview(Portrait portrait)
    {
        inRoom.Clear();
        portrait.MouseMove += (_, e) => Stroke(portrait, inRoom, e.GetPosition(portrait),
            e.LeftButton == MouseButtonState.Pressed || e.RightButton == MouseButtonState.Pressed || e.MiddleButton == MouseButtonState.Pressed ||
            (Keyboard.Modifiers & (ModifierKeys.Alt | ModifierKeys.Control)) != 0);
        portrait.MouseLeftButtonDown += (_, e) =>
        {
            InterruptPointer();
            if (!Presenting) Play("wink");
            e.Handled = true;
        };
        portrait.MouseLeave += (_, _) => inRoom.Clear();
    }
    static void Stroke(Portrait surface, HeadStroke stroke, Point pos, bool held)
    {
        if (held || !CanStroke || playlist && !Asleep || !surface.OnHead(pos, out var q))
        {
            stroke.Clear(); return;
        }
        if (!stroke.Move(pos.X, Time, surface.StrokeDistance)) return;
        InterruptPointer(); ignoreUntil = Time + 1.5;
        DismissSpeech(); canHover = Time + 5;
        lastVisit = Time; visitCount = Max(visitCount, 2);
        Play("pat", false, q.X);
        if (O.Mode != 0 && O.Hover && !Sound.Focusing && action == "pat") Speak("petting", false);
    }
    static void SampleHover(Point point, double now) => SampleHover(point, now, actor.IsMouseOver);
    static void SampleHover(Point point, double now, bool over)
    {
        if (!CanStroke || !over || !O.Hover || playlist || action is "sleepy" or "wake" or "grumpyWake" or "run" or "runLeft" ||
            Mouse.LeftButton == MouseButtonState.Pressed || Mouse.RightButton == MouseButtonState.Pressed || !actor.OnHead(point, out _))
        {
            hoverOrigin = null; greeted = false; return;
        }
        if (hoverOrigin == null || (point - hoverOrigin.Value).Length >= 6) { hoverOrigin = point; hoverAt = now; }
        if (!greeted && now - hoverAt >= .78 && now > canHover)
        {
            greeted = true; canHover = now + 5; Speak("hello");
        }
    }
}
