using static System.Math;

namespace Darling;

internal static partial class Hub
{
    static void SpeechChecks()
    {
        Assert(Testing && pet.Opacity == 0 && pet.IsVisible && bubble?.IsVisible != true, "isolated speech check");
        var sample = Speech("明天 09:00\n整理明天的组会记录和实验汇报内容", true);
        var size = sample.DesiredSize;
        int count = 0;
        foreach (var (area, height) in new[]
            { (new Rect(-1536,-70,1440,840),280d), (new Rect(0,28,1280,690),118d), (new Rect(0,28,1280,690),432d) })
            foreach (double scale in new[] { 120d, 192, 242, 520 })
                foreach (var edge in new[] { "", "left", "right", "top", "bottom" })
                    foreach (double dx in new[] { 0d, .5, 1 })
                        foreach (double dy in new[] { 0d, .5, 1 })
                        {
                            bool side = edge is "left" or "right";
                            double w = scale * (side ? 700 : edge == "" ? 1220 : 1030) / 1435;
                            double h = scale * (side ? 1030 : edge == "" ? 1710 : 700) / 1435;
                            double x = area.Left + (area.Width - w) * (edge == "left" ? 0 : edge == "right" ? 1 : dx);
                            double y = area.Top + (area.Height - h) * (edge == "top" ? 0 : edge == "bottom" ? 1 : dy);
                            var bounds = new Rect(x, y, w, h);
                            var face = edge == "" ? new Rect(x + w * .16, y + h * .125, w * .68, h * .33) : bounds;
                            var panel = new Rect(area.Right - bounds.Right >= 324 ? bounds.Right + 8 : bounds.Left - 324,
                                Clamp(y, area.Top, area.Bottom - height), 316, height);
                            var mark = new Rect(Clamp(x + w * .55, area.Left, area.Right - 64), Clamp(y - 50, area.Top, area.Bottom - 49), 64, 49);
                            foreach (Rect[] blocks in new Rect[][] { [], [mark], [mark, panel] })
                            {
                                var chosen = PlaceSpeech(bounds, edge, size, area, blocks);
                                var inner = Rect.Inflate(chosen.Bounds, -8, -8);
                                Assert(area.Contains(chosen.Bounds) && !inner.IntersectsWith(face) && !blocks.Any(inner.IntersectsWith),
                                    $"speech overlap {edge} at {bounds} in {area} panel {panel} mark {mark} result {chosen}");
                                count++;
                            }
                        }
        var work = new Rect(0, 0, 1280, 900);
        var home = new Rect(525, 342, 220, 306);
        var above = PlaceSpeech(home, "", size, work, []);
        Rect[] covered = [Rect.Inflate(above.Bounds, 30, 30), new Rect(0, 0, 565, 900), new Rect(704, 0, 576, 900)];
        var below = PlaceSpeech(home, "", size, work, covered[..1]);
        Assert(above.Side == SpeechSide.Above && !Rect.Inflate(below.Bounds, -8, -8).IntersectsWith(covered[0]), "speech avoids note");
        var forced = PlaceSpeech(home, "", size, work, [covered[0], new Rect(0, 300, 565, 288), new Rect(704, 300, 576, 288)]);
        Assert(forced.Side == SpeechSide.Below, "avoid three blockers");
        foreach (var direction in Enum.GetValues<SpeechSide>())
        {
            sample.PointAt(new(new Rect(size), direction, direction is SpeechSide.Above or SpeechSide.Below ? size.Width / 2 : size.Height / 2));
            sample.Arrange(new Rect(size));
            var tail = (FrameworkElement)((Canvas)sample.Children[1]).Children[0];
            Vector tip = tail.RenderTransform.Transform(new Point(0, 7)) - new Point();
            Assert(direction switch
            {
                SpeechSide.Above => tip.Y > 6,
                SpeechSide.Below => tip.Y < -6,
                SpeechSide.Left => tip.X > 6,
                _ => tip.X < -6
            }, "speech tail points toward pet " + direction);
            if (Environment.GetCommandLineArgs().Contains("--render")) Capture(sample, "speech-" + direction, true);
        }

        var previous = (bubble, panelProbe, pass, O.Edge, O.Left, O.Top, O.Monitor, O.Height, bubbleEnd);
        var probe = Overlay(new Border());
        probe.Opacity = 0;
        try
        {
            bubble = probe;
            panelProbe = true;
            pass = true;
            Say("穿透");
            Assert(!probe.IsVisible, "mouse pass suppresses speech");
            pass = false;
            Say("普通对话");
            Assert(probe.IsVisible && !probe.IsActive && NonInteractive(probe), "speech leaves applications clickable");
            void Follows(string reason)
            {
                Pump();
                var card = (SpeechCard)probe.Content;
                var expected = PlaceSpeech(PetBounds, O.Edge, card.DesiredSize, WorkArea(PetBounds), OrbitObstacles());
                Assert(card.Side == expected.Side && Abs(probe.Left - expected.Bounds.Left) < 1.1 &&
                    Abs(probe.Top - expected.Bounds.Top) < 1.1, "speech follows " + reason);
            }
            Resize(165);
            Follows("resize");
            O.Edge = "top"; SizePet();
            var screen = WorkArea(PetBounds);
            Place(screen.Left + screen.Width * .5 - pet.Width * .5, screen.Top, screen);
            Follows("top edge");
            Assert(probe.Content is SpeechCard { Side: SpeechSide.Below }, "top peek uses upward tail");
            FindPet();
            Follows("find pet");
            Say("查看日历", () => { });
            Assert(!NonInteractive(probe), "calendar link accepts clicks");
            pass = true;
            SyncPet();
            Assert(!probe.IsVisible && !speechFade.Running, "mouse pass closes speech immediately");
        }
        finally
        {
            DismissSpeech(false);
            probe.Close();
            (bubble, panelProbe, pass, O.Edge, O.Left, O.Top, O.Monitor, O.Height, bubbleEnd) = previous;
            Position(false);
            SaveOptions();
            Pump();
        }
        Console.WriteLine($"PASS speech · {count} placements / three blockers / four tail directions / resize / find / pointer pass and linked actions");
    }
}
