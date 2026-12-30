using static System.Math;

namespace Darling;

internal static partial class Hub
{
    static EdgeMotion? edgeMotion;

    static void BeginEdgePull(double now)
    {
        if (actor.Edge == "" && actor.EdgeView == null) return;
        var box = WorkArea(PetBounds);
        Point start = new(pet.Left + grab.X, pet.Top + grab.Y);
        EdgePose p;
        if (actor.EdgeView is { } view)
        {
            // The previous swing may still be settling. Catch the actual
            // point under the mouse before starting a new pendulum.
            double angle = view.Edge == "top" ? 0 :
                (actor.Pose?.Carry.Angle ?? 0) * Motion.Smooth((view.Open - .58) / .42);
            p = (view with { Angle = view.Angle + angle }).Pin(sourceGrip, start);
        }
        else
        {
            var transform = actor.HeadTransform();
            var head = transform.Transform(EdgePose.Head) + new Vector(pet.Left, pet.Top);
            p = new EdgePose(actor.Edge, head, actor.Unit, Atan2(transform.M12, transform.M11), 0, head.Y);
        }
        edgeMotion = new(p, start, box, false, EdgePose.Depth(p.Edge) + Breath(now) * .94, now);
        sourceGrip = edgeMotion.Grip;
    }

    static bool DragEdge(Point p, Vector delta, Rect work, double now)
    {
        if (edgeMotion != null && (edgeMotion.Box != work || !O.Peek))
        {
            // When changing displays, reconstruct the original panel grab
            // from the landmark. Never reuse the larger rotation envelope.
            grab = new Point((sourceGrip.X + 108) * O.Height / 1435d, (sourceGrip.Y + 225) * O.Height / 1435d);
            O.Edge = ""; SizePet();
        }
        if (edgeMotion != null)
        {
            edgeMotion.Move(p, now, AnimatedIdle);
            PaintEdge(now);
            return edgeMotion != null;
        }
        var frame = new Rect(p.X - grab.X, p.Y - grab.Y, pet.Width, pet.Height);
        var edge = PeekTarget(frame, work, delta, "");
        if (edge == "") return false;
        edgeMotion = new(EdgePose.Upright(edge, frame), p, work, true, EdgePose.Depth(edge) + Breath(now) * .94, now);
        PaintEdge(now);
        return true;
    }
    static void ReleaseEdge(double now)
    {
        var track = edgeMotion!;
        track.Release(now, AnimatedIdle, O.Snap);
        O.Edge = track.FinalEdge;
        O.Left = track.Destination.Left;
        O.Top = track.Destination.Top;
        PaintEdge(now);
    }
    static void PaintEdge(double now)
    {
        var track = edgeMotion;
        if (track == null) return;
        if (track.Released && !dragging && pressed != null) { track.Hold(now); return; }
        track.Advance(now, AnimatedIdle);
        if (track.Done || track.Free)
        {
            var target = track.Done ? track.Destination : track.Pose.Canvas;
            if (track.Free)
            {
                O.Edge = "";
                grab = new Point(track.Pointer.X - target.X, track.Pointer.Y - target.Y);
            }
            SizePet();
            pet.Left = target.X; pet.Top = target.Y;
            // A landing begins after the glide, when the real window
            // has replaced the temporary rotated panel.
            if (track.Done && action == "lifted") Play("land");
        }
        else
        {
            var raw = track.Pose;
            if (!track.Released && raw.Open > .98 && O.Peek)
            {
                string across = PeekTarget(raw.Canvas, track.Box, track.Delta, "");
                if (across != "" && across != track.Edge)
                {
                    var straight = (raw with { Open = 1, Angle = 0 }).Pin(track.Grip, track.Pointer);
                    track = edgeMotion = new(straight with { Edge = across }, track.Pointer, track.Box, true,
                        EdgePose.Depth(across) + Breath(now) * .94, now);
                    raw = track.Pose;
                }
            }
            var view = raw.Visible(track.Box);
            var panel = track.Panel(view);
            actor.Edge = view.Edge;
            actor.EdgeView = view with { Focus = view.Focus - new Vector(panel.Left, panel.Top) };
            if (pet.Width != panel.Width) pet.Width = panel.Width;
            if (pet.Height != panel.Height) pet.Height = panel.Height;
            if (pet.Left != panel.Left) pet.Left = panel.Left;
            if (pet.Top != panel.Top) pet.Top = panel.Top;
        }
        actor.InvalidateVisual();
    }
}
