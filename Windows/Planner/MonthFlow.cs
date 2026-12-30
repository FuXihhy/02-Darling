using System.Windows.Controls.Primitives;

namespace Darling;

internal static partial class Planner
{
    // Both endpoints are normalized to the same available height. Adjacent
    // months meet on Monday or share exactly one week. Keep one slot per week.
    private readonly record struct WeekBand(DateTime Start, double Top, double Height, double EndTop, double EndHeight,
        bool Outgoing, bool Incoming)
    {
        public (double Top, double Height) At(double t) =>
            (Top + t * (EndTop - Top), Height + t * (EndHeight - Height));
    }
    private static WeekBand[] MonthBands(DateTime from, DateTime to, bool expanded)
    {
        Dictionary<DateTime, (double Top, double Height)> Layout(DateTime selected)
        {
            var first = new DateTime(selected.Year, selected.Month, 1);
            var start = Monday(first);
            int weeks = ((first - start).Days + DateTime.DaysInMonth(first.Year, first.Month) + 6) / 7;
            var layout = new Dictionary<DateTime, (double, double)>();
            double top = 0;
            for (int i = 0; i < weeks; i++)
            {
                var day = start.AddDays(7 * i);
                double height = (expanded && day == Monday(selected) ? 1.85 : 1) / (weeks + (expanded ? .85 : 0));
                layout[day] = (top, height);
                top += height;
            }
            return layout;
        }
        var a = Layout(from);
        var b = Layout(to);
        var shared = a.Keys.FirstOrDefault(b.ContainsKey);
        double shiftA = Math.Sign((to - from).Days) * (a.GetValueOrDefault(shared).Height - 1);
        double shiftB = Math.Sign((to - from).Days) * (1 - b.GetValueOrDefault(shared).Height);
        return a.Keys.Union(b.Keys).Order().Select(day =>
        {
            bool old = a.TryGetValue(day, out var first);
            bool next = b.TryGetValue(day, out var last);
            if (!old) first = (last.Top + shiftB, last.Height);
            if (!next) last = (first.Top + shiftA, first.Height);
            return new WeekBand(day, first.Top, first.Height, last.Top, last.Height, old, next);
        }).ToArray();
    }

    private sealed class MonthFlow : Panel
    {
        public static readonly DependencyProperty ProgressProperty = DependencyProperty.Register(
            nameof(Progress), typeof(double), typeof(MonthFlow),
            new FrameworkPropertyMetadata(0d, FrameworkPropertyMetadataOptions.AffectsArrange));
        public double Progress { get => (double)GetValue(ProgressProperty); set => SetValue(ProgressProperty, value); }
        private readonly WeekBand[] bands;
        private Grid? shared;

        public MonthFlow(DateTime from, DateTime to, Func<DateTime, bool, DateTime, FrameworkElement> cell)
        {
            ClipToBounds = true;
            bands = MonthBands(from, to, expandedWeek);
            UniformGrid Week(DateTime monday, DateTime displayed)
            {
                var row = new UniformGrid { Columns = 7, ClipToBounds = true };
                bool tall = expandedWeek && monday == Monday(displayed);
                for (int i = 0; i < 7; i++) row.Children.Add(cell(monday.AddDays(i), tall, displayed));
                return row;
            }
            foreach (var band in bands)
            {
                if (band.Outgoing && band.Incoming && from != to)
                {
                    shared = new Grid();
                    shared.Children.Add(Week(band.Start, from));
                    shared.Children.Add(Week(band.Start, to));
                    Children.Add(shared);
                }
                else Children.Add(Week(band.Start, band.Outgoing ? from : to));
            }
        }
        protected override Size MeasureOverride(Size available)
        {
            foreach (UIElement child in Children) child.Measure(available);
            return new Size();
        }
        protected override Size ArrangeOverride(Size final)
        {
            double t = Progress;
            if (shared != null)
            {
                shared.Children[0].Opacity = 1 - t;
                shared.Children[1].Opacity = t;
            }
            for (int i = 0; i < bands.Length; i++)
            {
                var (top, height) = bands[i].At(t);
                Children[i].Arrange(new Rect(0, final.Height * top, final.Width, final.Height * height));
            }
            return final;
        }
    }
}
