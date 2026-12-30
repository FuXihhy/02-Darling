using System.Diagnostics;

namespace Darling;

// A reversible presentation clock. Use the compositor's cadence, skip repeated
// notifications for one frame, and only subscribe while something is moving.
internal sealed class PanelAnimator(double opening, double closing, Action<double> paint, Action<bool> finish)
{
    double time;
    TimeSpan? frame;
    public event Action<double>? Updated;
    public bool Running { get; private set; }
    public bool Opening { get; private set; }
    public double Position { get; private set; }
    public void Cancel()
    {
        if (Running) CompositionTarget.Rendering -= Render;
        Running = false;
    }
    public void Start(bool show, double initial, bool animate = true)
    {
        if (Running && Opening == show && animate) return;
        if (!Running) Position = initial;
        Opening = show;
        double target = show ? 1 : 0;
        if (!animate || Position == target || !SystemParameters.ClientAreaAnimation)
        {
            Cancel();
            paint(Position = target);
            finish(show);
            return;
        }
        time = Stopwatch.GetTimestamp() / (double)Stopwatch.Frequency;
        if (!Running)
        {
            Running = true; frame = null;
            paint(Position);
            CompositionTarget.Rendering += Render;
        }
    }
    void Render(object? sender, EventArgs args)
    {
        if (!Running) return;
        var stamp = ((RenderingEventArgs)args).RenderingTime;
        if (stamp == frame) return;
        frame = stamp;
        double now = Stopwatch.GetTimestamp() / (double)Stopwatch.Frequency;
        Position = Math.Clamp(Position + (now - time) / (Opening ? opening : -closing), 0, 1);
        time = now;
        paint(Position);
        Updated?.Invoke(Position);
        if (Position == (Opening ? 1 : 0))
        {
            Cancel();
            finish(Opening);
        }
    }
}
