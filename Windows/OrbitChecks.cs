using System.Windows.Input;

namespace Darling;

internal static partial class Hub
{
    static void OrbitChecks()
    {
        Assert(Testing && Main.Opacity == 0 && pet.Opacity == 0 && orbitPanel == null, "isolated orbit checks");
        var work = new Rect(0, 0, 1280, 800);
        var home = new Rect(540, 280, 206, 288);
        var clear = OrbitArc.Fit(home, "", work, .7);
        Rect Block(int i) => new(clear.At(i) - new Vector(20, 20), new Size(40, 40));
        Rect[] obstacles = [Block(0), Block(1), Block(2)];
        var fitted = OrbitArc.Fit(home, "", work, .7, obstacles);
        for (int i = 0; i < 3; i++)
            Assert(obstacles.All(r => !Rect.Inflate(r, fitted.Hit, fitted.Hit).Contains(fitted.At(i))), "orbit avoids all blockers");
        foreach (var edge in new[] { "top", "bottom", "left", "right" })
            foreach (var scale in new[] { .55, .7, 1.2 })
            {
                bool vertical = edge is "left" or "right";
                var box = new Rect(edge == "right" ? 1162 : 0, edge == "bottom" ? 682 : 0, vertical ? 118 : 174, vertical ? 174 : 118);
                var arc = OrbitArc.Fit(box, edge, work, scale, obstacles);
                var safe = Rect.Inflate(work, -arc.Hit, -arc.Hit);
                for (int i = 0; i < 3; i++)
                    Assert(safe.Contains(arc.At(i)) && (arc.At(i) - arc.At((i + 1) % 3)).Length > 2 * arc.Hit, "orbit at " + edge);
            }
        var actions = new List<int>();
        var input = new OrbitInput(_ => { }, actions.Add);
        input.ReleaseRight(-1, 4); Assert(actions.Count == 0, "short right release leaves menu visible");
        input.ReleaseRight(2, 100);
        input.Reset(); input.Move(1, true, 70); input.ReleaseRight(2, 100);
        input.Reset(); input.Move(2, true, 90); input.ReleaseRight(2, 100);
        input.Reset(); input.Press(2); input.ReleaseLeft(0);
        input.Reset(); input.Press(0); input.ReleaseLeft(0);
        Assert(actions.SequenceEqual([-1, -1, 2, -1, 0]), "only deliberate hide and matching left press/release");
        input.Reset(); input.KeyDown(Key.Tab, true); Assert(input.Hot == 2, "backward from no selection");
        input.KeyDown(Key.Tab, false); input.KeyDown(Key.Space, false);
        Assert(actions[^1] == 0, "forward wrap and space");
        input.Reset(); input.KeyDown(Key.Enter, false); Assert(actions[^1] == 1, "default keyboard action");

        var old = (O.Orbit, panelProbe, ignoreUntil);
        try
        {
            panelProbe = true;
            OpenOrbit();
            var initial = orbit!;
            void KeyPress(Key key)
            {
                var target = orbit!;
                var e = new KeyEventArgs(Keyboard.PrimaryDevice, PresentationSource.FromVisual(target)!, 0, key)
                { RoutedEvent = Keyboard.PreviewKeyDownEvent };
                target.RaiseEvent(e);
                Assert(e.Handled, "orbit key " + key);
            }
            Assert(initial.IsVisible && !initial.IsMouseCaptured && !initial.IsActive && initial.Opacity == 0, "nonactivating orbit probe");
            KeyPress(Key.Up); Assert(orbitInput!.Hot == 2, "up");
            KeyPress(Key.Right); Assert(orbitInput!.Hot == 0, "right wrap");
            KeyPress(Key.Down); KeyPress(Key.Left); Assert(orbitInput!.Hot == 0, "down and left");
            orbitFade.Start(true, 1, false);
            KeyPress(Key.Escape); Assert(orbit == null, "escape releases orbit");
            OpenOrbit();
            if (SystemParameters.ClientAreaAnimation) Assert(orbit == initial, "same arc reverses in place");
            Assert(orbitInput!.Hot == -1 && !NonInteractive(orbit!), "reopen clears highlight and accepts input");
            KeyPress(Key.Tab); KeyPress(Key.Tab); KeyPress(Key.Enter);
            Assert(orbit == null && current == "我的 02" && pet.IsVisible, "enter opens workspace");
            O.Orbit = 1.2;
            OpenOrbit();
            Assert(orbit != initial && orbitLayout.Scale == 1.2 && !initial.IsVisible, "recalculate changed layout");
            CloseOrbit(); ForceCloseOrbit(); Pump();
            Assert(orbitPanel == null && orbit == null && orbitInput == null && !orbitFade.Running, "immediate orbit retirement");
        }
        finally
        {
            ForceCloseOrbit();
            (O.Orbit, panelProbe, ignoreUntil) = old;
        }
        Console.WriteLine("PASS orbit · 3 blockers / 4 edges × 3 scales / deliberate drag / keyboard / reopen / forced dismissal");
    }
}
