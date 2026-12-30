using System.Buffers;
using System.Windows.Media.Imaging;
using UV = System.Numerics.Vector2;
using BGRA = System.Numerics.Vector4;
using static System.Math;

namespace Darling;

internal sealed partial class Portrait
{
    // RigTurn.swift changes only the head. The collar, arms and long locks
    // remain in the original skeleton while the gaze turns into the run.
    private static void TurningFace(DrawingContext g, Motion m, string action, double unit = .25)
    {
        if (m.turn <= .0001) { Face(g, m, action); return; }
        if (m.turn >= .9999)
        {
            g.PushTransform(new MatrixTransform(-1, 0, 0, 1, HeadTurn.Mirror, 0));
            HeadTurn.Reflected(g, m, action);
            g.Pop();
            return;
        }
        HeadTurn.PaintTurn(g, m, action, Clamp(Ceiling(unit * 4) / 4, .25, 1));
    }

    private static class HeadTurn
    {
        internal const int Mirror = 2 * 508;
        private const int X0 = 96, Y0 = -52, W = 824, H = 892, N = 13;
        private static readonly UV origin = new(X0, Y0);
        private static readonly Rect bounds = new(X0, Y0, W, H);

        // The two 3/4 views share sockets along these 13 anatomical sections.
        private static readonly UV[] rows =
        [
            new(100, -48),
            new(184, -48),
            new(304, -48),
            new(389, -48),
            new(445, -48),
            new(520, -48),
            new(591, -48),
            new(680, -48),
            new(740, -48),
            new(790, -48),
            new(820, -48),
            new(865, -48),
            new(916, -48),
            new(100, 49),
            new(184, 49),
            new(298, 49),
            new(405, 49),
            new(466, 53),
            new(518, 49),
            new(593, 61),
            new(708, 91),
            new(794, 113),
            new(805, 113),
            new(833, 116),
            new(874, 119),
            new(916, 123),
            new(100, 112),
            new(193, 112),
            new(300, 112),
            new(406, 128),
            new(446, 112),
            new(471, 101),
            new(578, 94),
            new(732, 150),
            new(761, 157),
            new(789, 157),
            new(821, 160),
            new(874, 154),
            new(916, 155),
            new(100, 180),
            new(203, 180),
            new(303, 190),
            new(417, 161),
            new(441, 149),
            new(472, 140),
            new(574, 136),
            new(712, 176),
            new(744, 194),
            new(769, 203),
            new(829, 217),
            new(873, 215),
            new(916, 215),
            new(100, 264),
            new(205, 264),
            new(294, 267),
            new(352, 279),
            new(450, 273),
            new(514, 268),
            new(579, 265),
            new(638, 286),
            new(685, 291),
            new(749, 295),
            new(818, 294),
            new(872, 294),
            new(916, 294),
            new(100, 364),
            new(201, 360),
            new(303, 357),
            new(370, 365),
            new(445, 363),
            new(524, 389),
            new(575, 401),
            new(623, 412),
            new(666, 398),
            new(741, 406),
            new(818, 390),
            new(862, 395),
            new(916, 392),
            new(100, 420),
            new(202, 420),
            new(302, 426),
            new(377, 409),
            new(447, 403),
            new(508, 415),
            new(587, 439),
            new(627, 439),
            new(660, 435),
            new(732, 440),
            new(809, 446),
            new(869, 448),
            new(916, 448),
            new(100, 487),
            new(208, 481),
            new(335, 483),
            new(386, 454),
            new(443, 444),
            new(580, 481),
            new(595, 481),
            new(610, 481),
            new(655, 468),
            new(720, 478),
            new(808, 491),
            new(872, 490),
            new(916, 490),
            new(100, 542),
            new(205, 535),
            new(343, 516),
            new(397, 512),
            new(450, 509),
            new(502, 506),
            new(547, 511),
            new(591, 520),
            new(655, 513),
            new(708, 515),
            new(804, 550),
            new(872, 545),
            new(916, 545),
            new(100, 600),
            new(210, 599),
            new(358, 569),
            new(402, 536),
            new(452, 564),
            new(511, 539),
            new(540, 552),
            new(577, 548),
            new(647, 577),
            new(696, 546),
            new(796, 596),
            new(872, 600),
            new(916, 600),
            new(100, 647),
            new(218, 653),
            new(348, 637),
            new(409, 603),
            new(456, 599),
            new(509, 582),
            new(561, 588),
            new(604, 585),
            new(655, 607),
            new(667, 605),
            new(810, 651),
            new(872, 651),
            new(916, 651),
            new(100, 680),
            new(190, 680),
            new(297, 680),
            new(367, 680),
            new(414, 680),
            new(462, 680),
            new(508, 680),
            new(554, 680),
            new(602, 680),
            new(649, 680),
            new(719, 680),
            new(826, 680),
            new(916, 680),
            new(100, 836),
            new(190, 836),
            new(297, 836),
            new(367, 836),
            new(414, 836),
            new(462, 836),
            new(508, 836),
            new(554, 836),
            new(602, 836),
            new(649, 836),
            new(719, 836),
            new(826, 836),
            new(916, 836),
        ];

        private readonly record struct Vertex(UV Position, UV A, UV B, float Exposure);

        private static Vertex[] Surface(float t, float scale)
        {
            const float angle = .37f;
            float yaw = angle * (1 - 2 * t);
            float lateral = MathF.Cos(yaw) / MathF.Cos(angle);
            float depth = MathF.Sin(yaw) / MathF.Sin(angle);
            var vertices = new Vertex[rows.Length];
            for (int i = 0; i < vertices.Length; i++)
            {
                var a = rows[i];
                var b = rows[i + N - 1 - 2 * (i % N)];
                var right = new UV(Mirror - b.X, b.Y);
                float side = (a.X - right.X) * .5f;
                float z = (a.X + right.X - Mirror) * .5f;
                float radius = Max(0, 1 - Abs(z) / 328);
                float x = Mirror * .5f + z * (1 + (lateral - 1) * radius) + side * depth;
                float y = (a.Y + right.Y) * .5f + (a.Y - right.Y) * .5f * depth;
                float weight = Clamp(z / 202, -1, 1) * Clamp(y / 210, .43f, 1);
                float q = Clamp(.5f + (t - .5f + weight * .35f) / .15f, 0, 1);
                vertices[i] = new Vertex((new UV(x, y) - origin) * scale,
                    a - origin, b - origin, q * q * (3 - 2 * q));
            }
            return vertices;
        }

        internal static void Reflected(DrawingContext g, Motion m, string action)
        {
            var saved = m.look;
            try
            {
                m.look = new Point(-saved.X, saved.Y);
                Face(g, m, action);
            }
            finally { m.look = saved; }
        }

        // Reuse the projection targets on the UI thread. The source is
        // supersampled at twice the output density, up to the native plate.
        private sealed class Views(int width, int height)
        {
            public int Width => width;
            public float Scale => (float)width / W;
            private readonly RenderTargetBitmap target = new(width, height, 96, 96, PixelFormats.Pbgra32);
            public readonly uint[] Main = new uint[width * height], Other = new uint[width * height];

            public void Render(Motion m, string action, bool other)
            {
                var visual = new DrawingVisual();
                RenderOptions.SetBitmapScalingMode(visual, BitmapScalingMode.HighQuality);
                using (var dc = visual.RenderOpen())
                {
                    dc.PushTransform(new ScaleTransform(Scale, Scale));
                    dc.PushTransform(new TranslateTransform(-X0, -Y0));
                    if (other) Reflected(dc, m, action); else Face(dc, m, action);
                    dc.Pop();
                    dc.Pop();
                }
                target.Clear();
                target.Render(visual);
                target.CopyPixels(other ? Other : Main, width * 4, 0);
            }
        }
        [ThreadStatic] private static Views? views;

        private static BGRA Channels(uint p) => new(p & 255, (p >> 8) & 255, (p >> 16) & 255, p >> 24);

        private static BGRA Sample(uint[] pixels, int stride, UV uv)
        {
            // Every landmark stays at least two pixels inside the source.
            int x = (int)uv.X, y = (int)uv.Y;
            int i = y * stride + x;
            float s = uv.X - x, t = uv.Y - y;
            var top = BGRA.Lerp(Channels(pixels[i]), Channels(pixels[i + 1]), s);
            var bottom = BGRA.Lerp(Channels(pixels[i + stride]), Channels(pixels[i + stride + 1]), s);
            return BGRA.Lerp(top, bottom, t);
        }

        private static void Triangle(Vertex a, Vertex b, Vertex c, Views source, uint[] output, int w, int h)
        {
            var u = b.Position - a.Position;
            var v = c.Position - a.Position;
            float det = u.X * v.Y - u.Y * v.X;
            if (Abs(det) <= .001f) return;
            var du = new UV(v.Y, -u.Y) / det;
            var dv = new UV(-v.X, u.X) / det;
            var start = UV.Min(a.Position, UV.Min(b.Position, c.Position));
            var end = UV.Max(a.Position, UV.Max(b.Position, c.Position));
            int x0 = Max(0, (int)start.X), x1 = Min(w, (int)end.X + 1);
            int y0 = Max(0, (int)start.Y), y1 = Min(h, (int)end.Y + 1);
            var half = new UV(.5f);
            float scale = source.Scale;
            for (int y = y0; y < y1; y++)
            {
                var k = dv * (y + .5f - a.Position.Y);
                for (int x = x0; x < x1; x++)
                {
                    var f = k + du * (x + .5f - a.Position.X);
                    if (f.X < -.00001f || f.Y < -.00001f || f.X + f.Y > 1.00001f) continue;
                    float r = 1 - f.X - f.Y;
                    float mix = a.Exposure * r + b.Exposure * f.X + c.Exposure * f.Y;
                    var value = BGRA.Zero;
                    if (mix < 1)
                        value = Sample(source.Main, source.Width, (a.A * r + b.A * f.X + c.A * f.Y) * scale - half) * (1 - mix);
                    if (mix > 0)
                        value += Sample(source.Other, source.Width, (a.B * r + b.B * f.X + c.B * f.Y) * scale - half) * mix;
                    value += new BGRA(.5f);
                    output[y * w + x] = (uint)value.X | ((uint)value.Y << 8) | ((uint)value.Z << 16) | ((uint)value.W << 24);
                }
            }
        }

        private static BitmapSource Project(Vertex[] vertices, Motion m, string action, double scale)
        {
            int w = (int)(W * scale), h = (int)(H * scale);
            int width = Min(2 * w, W);
            if (views == null || views.Width != width) views = new Views(width, Min(2 * h, H));
            var source = views;
            source.Render(m, action, false);
            source.Render(m, action, true);
            var pixels = ArrayPool<uint>.Shared.Rent(w * h);
            try
            {
                Array.Clear(pixels, 0, w * h);
                for (int y = 1; y < N; y++)
                    for (int x = 1; x < N; x++)
                    {
                        int i = y * N + x;
                        var tl = vertices[i - N - 1];
                        var tr = vertices[i - N];
                        var bl = vertices[i - 1];
                        var br = vertices[i];
                        Triangle(tl, tr, br, source, pixels, w, h);
                        Triangle(tl, br, bl, source, pixels, w, h);
                    }
                var image = BitmapSource.Create(w, h, 96, 96, PixelFormats.Pbgra32, null, pixels, w * 4);
                image.Freeze();
                return image;
            }
            finally { ArrayPool<uint>.Shared.Return(pixels); }
        }

        // Clip the outer contour to a single crown, then bring the two horn
        // silhouettes forward in their own projected coordinates.
        private enum Crown { Shell, Contour, Edge, Mask }

        private static Geometry Dome(double x, double inset, Crown mode)
        {
            var geometry = new StreamGeometry();
            using var p = geometry.Open();
            p.BeginFigure(new Point(x - 309, 322), mode != Crown.Contour, mode != Crown.Contour);
            p.BezierTo(new(x - 294, 141 + inset), new(x - 195, 12 + inset), new(x, 12 + inset), true, true);
            p.BezierTo(new(x + 195, 12 + inset), new(x + 294, 141 + inset), new(x + 309, 322), true, true);
            if (mode == Crown.Mask)
            {
                p.LineTo(new(924, 620), true, true);
                p.LineTo(new(924, 850), true, true);
                p.LineTo(new(93, 850), true, true);
                p.LineTo(new(93, 620), true, true);
            }
            else if (mode == Crown.Edge)
            {
                p.BezierTo(new(x + 300, 153), new(x + 155, 57), new(x, 57), true, true);
                p.BezierTo(new(x - 155, 57), new(x - 300, 153), new(x - 309, 322), true, true);
            }
            return geometry;
        }

        private static Geometry Horns(Vertex[] vertices, double scale)
        {
            var geometry = new StreamGeometry();
            using var p = geometry.Open();
            Point At(int index) => new(vertices[index].Position.X / scale + X0, vertices[index].Position.Y / scale + Y0);
            for (int col = 4; col <= 8; col += 4)
            {
                var apex = At(N + col);
                var root = At(3 * N + col);
                var delta = (root - apex) / 3;
                p.BeginFigure(new Point(apex.X - 7, apex.Y - 7), true, true);
                p.LineTo(new(apex.X + 7, apex.Y - 7), true, true);
                p.BezierTo(new(apex.X + 36 + delta.X, apex.Y + delta.Y), new(root.X + 39, root.Y - delta.Y),
                    new(root.X + 8, root.Y + 8), true, true);
                p.LineTo(new(root.X - 8, root.Y + 8), true, true);
                p.BezierTo(new(root.X - 39, root.Y - delta.Y), new(apex.X - 36 + delta.X, apex.Y + delta.Y),
                    new(apex.X - 7, apex.Y - 7), true, true);
            }
            return geometry;
        }

        public static void PaintTurn(DrawingContext g, Motion m, string action, double scale)
        {
            var vertices = Surface((float)m.turn, (float)scale);
            var image = Project(vertices, m, action, scale);
            double cover = Motion.Smooth((Min(m.turn, 1 - m.turn) - .10) / .12) * (1 - m.music);
            if (cover <= .0001) { g.DrawImage(image, bounds); return; }
            double center = 519 - 22 * m.turn;
            g.PushClip(Dome(center, -2 - 103 * (1 - cover), Crown.Mask));
            g.PushOpacity(cover);
            g.DrawGeometry(Paint("FFB0BA"), null, Dome(center, 0, Crown.Shell));
            g.Pop();
            g.DrawImage(image, bounds);
            g.PushOpacity(cover);
            g.DrawGeometry(Paint("FFBAC2"), null, Dome(center, 0, Crown.Edge));
            g.DrawGeometry(null, Line("FFF2F0", 7), Dome(center, 6, Crown.Contour));
            g.DrawGeometry(null, Line("471726", 5), Dome(center, 0, Crown.Contour));
            g.Pop();
            g.PushClip(Horns(vertices, scale));
            g.DrawImage(image, bounds);
            g.Pop();
            g.Pop();
        }
    }
}
