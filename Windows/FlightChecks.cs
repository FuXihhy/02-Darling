namespace Darling;

internal static partial class Hub
{
    static void FlightChecks()
    {
        Assert(Testing && pet.IsVisible, "isolated shuttle test");
        var area = WorkArea(PetBounds);
        var saved = (actor.Action, actor.Phase, actor.Pose);
        foreach (string key in new[] { "hop", "sleepy", "runLeft", "pat", "taste" })
        {
            actor.Action = key; actor.Phase = key == "hop" ? .46 : .42;
            var origin = actor.Pose = new Motion(key, actor.Phase, Duration(key), 9, new Point(.2, .5), 0, 1, true, 1, 0, 0);
            var shot = new Shuttle(area, PetBounds, O.Height, false, actor, Duration(key));
            var opening = shot.Joints(0);
            Assert(Math.Abs(origin.hipsY - opening.hipsY) + Math.Abs(origin.left.lift - opening.left.lift) +
                Math.Abs(origin.leftArm - opening.leftArm) + Math.Abs(origin.headTilt - opening.headTilt) +
                Math.Abs(origin.turn - opening.turn) + Math.Abs(origin.bed - opening.bed) +
                (opening.Candy() - origin.Candy()).Length < .001, "shuttle starts at painted " + key);
            Assert(opening.Fading?.Single().Key == key && shot.Joints(.55).Fading == null, "outgoing effect " + key);
        }
        (actor.Action, actor.Phase, actor.Pose) = saved;
        foreach (string edge in new[] { "left", "top", "right", "bottom" })
        {
            var stage = new Rect(0, 0, 900, 650);
            bool side = edge is "left" or "right";
            var size = side ? new Size(105, 154.5) : new Size(154.5, 105);
            var anchor = new Point(side ? edge == "left" ? 0 : stage.Width - size.Width : 380,
                !side ? edge == "top" ? 0 : stage.Height - size.Height : 240);
            var portrait = new Portrait { Edge = edge, Pose = new Motion("", 0, 1, 0, default, 0, 0, false, 1, 0, 0) };
            portrait.Measure(size); portrait.Arrange(new Rect(size));
            var shot = new Shuttle(stage, new Rect(anchor, size), 215, false, portrait);
            shot.Measure(stage.Size); shot.Arrange(stage);
            Assert(shot.Reveal > 0 && shot.End > Shuttle.Duration, "edge launch has time to stand up");
            foreach (var t in new[] { 0, shot.Reveal / 2, shot.Reveal })
            {
                shot.Progress = t; shot.InvalidateVisual();
                Capture(shot, "shuttle-" + edge + "-" + (int)(100 * t), false);
            }
        }
        var home = PetBounds;
        void Request(bool show)
        {
            visible = show; Play(""); Fly(show);
            Assert(!pet.IsVisible && flight is { IsVisible: true, Opacity: 0 } && (GetWindowLongW(Handle(flight), -20) & 32) != 0,
                "one transparent click-through flight window");
        }
        Request(false);
        var departing = ship!;
        Assert(departing.Progress == 0, "first flight starts at the current desktop frame");
        var wave = departing.Joints(.26);
        Assert(wave.palm == 1 && departing.Joints(.8).left.lift > 100, "open palm, step over door");
        foreach (double t in new[] { .18, .78, 1.1, 1.95 })
        {
            departing.Progress = t;
            Request(true);
            Assert(ship == departing && ship.Progress == t && !ship.Inbound, "reverse at exact frame");
            lastFlight -= .04; StepFlight();
            Assert(ship == departing && ship.Progress < t, "return clock");
            var back = departing.Progress;
            Request(false);
            Assert(ship == departing && ship.Progress == back, "reverse again without a jump");
        }
        lastFlight -= 3; StepFlight();
        Assert(flight == null && ship == null && !pet.IsVisible, "hide completed once");
        Request(true);
        Assert(ship!.Inbound && ship.Progress == ship.End && ship.Joints(.26).leftElbow > wave.leftElbow, "distinct recall gesture");
        lastFlight -= 4; StepFlight();
        Assert(flight == null && ship == null && pet.IsVisible && PetBounds == home && handoff.Settling, "land in original position with pose handoff");
        bubble?.Hide();
        Console.WriteLine("PASS shuttle · 5 interrupted poses / 4 edge reveals / open palm / 4 double reversals / click-through / return and landing");
    }
}
