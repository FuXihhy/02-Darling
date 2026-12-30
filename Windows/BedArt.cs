using System.Globalization;
using static System.Math;

namespace Darling;

// RigSleep.swift, RigBed.swift and the sleep marks from Illustration.swift.
// The scene stays in the same coordinates as the original 1064 x 1478 plate.
internal static class BedArt
{
    private const int Plum = 0x422334;
    private static double Breath(double time) => .5 - .5 * Cos(time * (2 * PI / 4.5));

    // Both the pointer and the artwork use the exact same pose. Remove the
    // existing head transform before applying the trajectory of the pillow.
    public static Matrix Transform(double amount, Matrix skull, double time)
    {
        if (amount <= 0) return Matrix.Identity;
        var origin = skull.Transform(new Point(510, 320));
        var air = Breath(time);
        var swing = Sin(PI * amount);
        double x = origin.X + (213 - origin.X) * amount + 21 * swing;
        double y = origin.Y + (1007 - 4 * air - origin.Y) * amount - 78 * swing + 115 * swing * swing * amount;
        var angle = Atan2(skull.M12, skull.M11) * (1 - amount) - (1.20 + .006 * air) * amount;
        var scale = 1 - .385 * amount - .041 * swing;

        skull.Invert();
        skull.Translate(-510, -320);
        skull.Scale(scale, scale);
        skull.Rotate(angle * 180 / PI);
        skull.Translate(x, y);
        return skull;
    }

    public static Geometry Clip(double amount)
    {
        var hem = Motion.Smooth((amount - .43) / .19);
        return new RectangleGeometry(new Rect(-108, -225, 1220, 1710 - 249 * hem));
    }

    public static void Back(DrawingContext g, double amount, double time)
    {
        var room = Motion.Smooth((amount - .06) / .62);
        if (room > 0)
        {
            g.PushOpacity(room);
            g.PushTransform(new TranslateTransform(0, 48 * (1 - room)));
            g.DrawDrawing(window);
            for (int i = 0; i < stars.Length; i++)
            {
                var (x, y, radius) = stars[i];
                double r = radius * (.83 + .17 * Sin(1.51 * time + i * 2));
                g.PushTransform(new MatrixTransform(r, 0, 0, r, x, y));
                g.DrawDrawing(spark);
                g.Pop();
            }
            g.Pop();
            g.Pop();
        }
        var bed = Motion.Smooth(amount / .40);
        if (bed <= 0) return;
        g.PushOpacity(bed);
        g.PushTransform(new ScaleTransform(.87 + .13 * bed, .72 + .28 * bed, 502, 1435));
        g.DrawDrawing(frame);
        g.Pop();
        g.Pop();
    }

    public static void Front(DrawingContext g, double amount, double time)
    {
        var fold = Motion.Smooth((amount - .29) / .40);
        if (fold <= 0) return;
        g.PushOpacity(Motion.Smooth(fold / .50));
        g.PushTransform(new ScaleTransform(.66 + .34 * fold, .20 + .80 * fold, 991, 1370));
        // Cache the small 9-unit rise in quarter units. Only the turned hem,
        // two highlights and two ornaments move with each breath.
        int phase = (int)Round(36 * Breath(time));
        g.DrawDrawing(quilts[phase] ??= Layer(ctx => Quilt(ctx, phase * .25)));
        g.Pop();
        g.Pop();
    }

    public static void Hair(DrawingContext g, Motion pose, Action draw)
    {
        double fall = pose.hair * .54 - pose.headTilt * .48;
        double tuck = Motion.Smooth((pose.bed - .36) / .62);
        if (tuck > 0)
        {
            g.PushOpacity(Motion.Smooth(tuck / .22));
            g.PushTransform(new RotateTransform((1 - tuck) * .40 * 180 / PI, 803, 349));
            g.DrawDrawing(farLock);
            g.Pop();
            g.Pop();
        }
        void Lock(double left, double x, double y, double angle)
        {
            g.PushClip(new RectangleGeometry(new Rect(left, 170, 620, 1020)));
            g.PushTransform(new RotateTransform(angle * 180 / PI, x, y));
            draw();
            g.Pop();
            g.Pop();
        }
        Lock(-80, 188, 447, fall - .37 * tuck);
        Lock(531, 818, 359, fall + .47 * tuck);
    }

    public static void Dozing(DrawingContext g, Motion pose, string action, double phase, double bed)
    {
        if (pose.sleepy <= 0 || action is not ("sleepy" or "wake" or "grumpyWake")) return;
        var rest = pose.sleepy * (action == "sleepy" ? Motion.Smooth((phase * 37.4 - 2.15) / .46) : 1);
        for (int i = 0; i < 2 && rest > 0; i++)
        {
            var cycle = (pose.clock - .94 * i) / 4.5;
            double u = (cycle - Floor(cycle)) * 4.5 / 2.05;
            if (u <= 0 || u >= 1) continue;
            var size = 53 + u * 25;
            g.PushOpacity(Sin(PI * u) * rest * .90);
            g.PushTransform(new MatrixTransform(size, 0, 0, size, 910 + u * 82 - 761 * bed, 348 - u * 246 + 349 * bed));
            g.DrawDrawing(snooze);
            g.Pop();
            g.Pop();
        }
    }

    private static DrawingGroup Layer(Action<DrawingContext> draw)
    {
        var layer = new DrawingGroup();
        using (var g = layer.Open()) draw(g);
        layer.Freeze();
        return layer;
    }

    private static readonly DrawingGroup frame = Layer(Behind);
    private static readonly DrawingGroup window = Layer(Window);
    private static readonly DrawingGroup farLock = Layer(PillowHair);
    private static readonly DrawingGroup?[] quilts = new DrawingGroup?[37];
    private static readonly DrawingGroup snooze = Layer(g =>
    {
        var type = new Typeface(new FontFamily("Segoe UI"), FontStyles.Normal, FontWeights.SemiBold, FontStretches.Normal);
        var text = new FormattedText("z", CultureInfo.InvariantCulture, FlowDirection.LeftToRight, type, 80, Brushes.Black, 1);
        g.PushTransform(new ScaleTransform(1d / 80, 1d / 80));
        g.DrawGeometry(Ink(0x734275), Stroke(0xffffff, 4.8), text.BuildGeometry(default));
        g.Pop();
    });
    private static readonly (int X, int Y, int Radius)[] stars =
    [
        (372, 716, 7),
        (427, 596, 16),
        (527, 690, 9),
        (569, 490, 9),
        (490, 779, 14),
        (700, 466, 7),
        (829, 758, 16),
        (924, 652, 9),
        (874, 549, 5),
        (713, 790, 6)
    ];
    private static readonly DrawingGroup spark = Layer(g =>
        new Canvas(g).Fill([[0, -1.4], [0, 0, 1, 0], [0, 0, 0, 1.4], [0, 0, -1, 0], [0, 0, 0, -1.4]], 0xfff6cf));

    private static Color ColorOf(int value, double alpha = 1) =>
        Color.FromArgb((byte)Round(255 * alpha), (byte)(value >> 16), (byte)(value >> 8), (byte)value);

    private static SolidColorBrush Ink(int value, double alpha = 1) => new(ColorOf(value, alpha));

    private static Pen Stroke(int color, double width) => new(Ink(color), width)
    {
        StartLineCap = PenLineCap.Round,
        EndLineCap = PenLineCap.Round,
        LineJoin = PenLineJoin.Round
    };

    private static LinearGradientBrush Wash(int[] colors, Point from, Point to)
    {
        var ramp = new LinearGradientBrush { MappingMode = BrushMappingMode.Absolute, StartPoint = from, EndPoint = to };
        for (int i = 0; i < colors.Length; i++)
            ramp.GradientStops.Add(new GradientStop(ColorOf(colors[i]), (double)i / (colors.Length - 1)));
        return ramp;
    }

    // Retain the Swift outlines as arrays of endpoint, quadratic or cubic
    // coordinates. Closing the fill explicitly preserves the seam strokes.
    private static StreamGeometry Path(double[][] points, bool closed = true)
    {
        var geometry = new StreamGeometry { FillRule = FillRule.Nonzero };
        using var path = geometry.Open();
        path.BeginFigure(new Point(points[0][0], points[0][1]), closed, closed);
        for (int i = 1; i < points.Length; i++)
        {
            var p = points[i];
            var end = new Point(p[^2], p[^1]);
            if (p.Length == 6) path.BezierTo(new(p[0], p[1]), new(p[2], p[3]), end, true, true);
            else if (p.Length == 4) path.QuadraticBezierTo(new(p[0], p[1]), end, true, true);
            else path.LineTo(end, true, true);
        }
        return geometry;
    }

    private sealed class Canvas(DrawingContext g)
    {
        public void Fill(double[][] points, int color, int? edge = null, double width = 5) =>
            g.DrawGeometry(Ink(color), edge.HasValue ? Stroke(edge.Value, width) : null, Path(points));

        public void Line(double[][] points, int color, double width) =>
            g.DrawGeometry(null, Stroke(color, width), Path(points, false));

        public void Box(double x, double y, double w, double h, double r, int color, int? edge = null, double width = 5) =>
            g.DrawRoundedRectangle(Ink(color), edge.HasValue ? Stroke(edge.Value, width) : null, new Rect(x, y, w, h), r, r);

        public void Blossom(double x, double y, double radius, double angle)
        {
            var petal = Path([[0, -2], [-10, -10, -11, -23, -3, -23], [0, -21], [3, -23], [11, -23, 10, -10, 0, -2]]);
            var cream = Ink(0xfff6df);
            g.PushTransform(new MatrixTransform(radius / 24, 0, 0, radius / 24, x, y));
            for (int i = 0; i < 5; i++)
            {
                g.PushTransform(new RotateTransform(angle * 180 / PI + i * 72));
                g.DrawGeometry(cream, null, petal);
                g.Pop();
            }
            Box(-4, -4, 8, 8, 4, 0xe98379);
            g.Pop();
        }

        public void Star(double x, double y, double radius, int color)
        {
            g.PushTransform(new MatrixTransform(radius / 20, 0, 0, radius / 20, x, y));
            Fill([[0, -24], [3, -4, 18, 0], [4, 2, 0, 24], [-4, 3, -18, 0], [-4, -3, 0, -24]], color);
            g.Pop();
        }
    }

    private static void PillowHair(DrawingContext g)
    {
        var b = new Canvas(g);
        var shape = Path([[510, 366],
            [733, 294],
            [808, 345],
            [840, 503, 745, 713, 562, 824],
            [611, 758, 624, 722, 641, 663],
            [570, 791, 456, 803, 368, 896],
            [391, 842, 406, 829],
            [355, 872, 323, 921, 282, 957],
            [352, 790, 354, 523, 510, 366]]);
        g.DrawGeometry(Wash([0xf999a8, 0xc54b68, 0x93263e, 0xa73756, 0xf8869d, 0xffc3cd],
            new Point(248, 497), new Point(827, 490)), null, shape);
        g.PushClip(shape);
        b.Fill([[742, 344], [819, 552, 616, 662, 494, 759], [675, 706, 856, 581, 803, 344]], 0xffa7b1);
        b.Fill([[789, 462], [766, 557, 737, 586, 706, 626], [800, 550, 794, 501, 789, 462]], 0xffe0db);
        g.Pop();
        g.DrawGeometry(null, Stroke(0x4c1c31, 6), shape);
        b.Line([[799, 369], [874, 513, 675, 730, 626, 736]], 0xa74662, 3);
    }

    private static void Window(DrawingContext g)
    {
        var b = new Canvas(g);
        var arch = Path([[297, 1087],
            [297, 766],
            [297, 553, 443, 401, 646, 401],
            [849, 401, 995, 553, 995, 766],
            [995, 1087],
            [297, 1087]]);
        g.DrawGeometry(null, Stroke(0x50345c, 36), arch);
        g.DrawGeometry(null, Stroke(0xffe0c0, 24), arch);
        g.DrawGeometry(null, Stroke(0xfff2de, 10), arch);
        g.PushClip(arch);
        g.DrawGeometry(Wash([0x252552, 0x4a4c93, 0x9187ca, 0xffbdbe],
            new Point(610, 409), new Point(626, 1087)), null, arch);
        var center = new Point(772, 601);
        var halo = new RadialGradientBrush
        {
            GradientOrigin = center,
            Center = center,
            MappingMode = BrushMappingMode.Absolute,
            RadiusX = 177,
            RadiusY = 177,
            GradientStops = new GradientStopCollection
            {
                new GradientStop(ColorOf(0xffdfb0, 0), 0),
                new GradientStop(ColorOf(0xffdfb0, 0), 10d / 177),
                new GradientStop(ColorOf(0xffdfb0, .29), 10d / 177),
                new GradientStop(ColorOf(0xffd5ab, 0), 1)
            }
        };
        g.DrawEllipse(halo, null, center, 177, 177);
        b.Fill([[792, 520], [709, 492, 649, 580, 696, 649], [739, 710, 837, 699, 860, 618], [777, 658, 730, 552, 792, 520]], 0xffe198);
        b.Fill([[789, 519], [725, 504, 656, 583, 708, 647], [741, 683, 810, 689, 850, 628], [774, 651, 727, 554, 789, 519]], 0xfff3c6);
        g.DrawGeometry(Ink(0xfedceb, .54), null, Path([[289, 952],
            [367, 857, 410, 884, 469, 917],
            [554, 799, 680, 929, 698, 953],
            [735, 907, 779, 927, 791, 952],
            [875, 840, 953, 844, 1016, 880],
            [1011, 1118],
            [270, 1126]]));
        g.DrawGeometry(Ink(0xfbe5fa, .70), null, Path([[297, 959],
            [483, 847, 632, 963, 712, 1023],
            [789, 949, 874, 981, 892, 996],
            [929, 926, 984, 930, 1006, 954],
            [1006, 1114],
            [272, 1114]]));
        b.Line([[602, 403], [602, 1095]], 0x4c395d, 26);
        b.Line([[602, 403], [602, 1095]], 0xffe3c9, 14);
        g.Pop();
    }

    private static void Behind(DrawingContext g)
    {
        var b = new Canvas(g);
        // Lacquered feet and the padded headboard.
        foreach (double x in new[] { 2, 932 })
        {
            b.Fill([[x, 1320], [x + 87, 1320], [x + 75, 1421], [x + 67, 1440, x + 22, 1440, x + 16, 1421]],
                   0x763f4a, Plum, 6);
            b.Fill([[x + 10, 1348], [x + 28, 1348], [x + 32, 1411], [x + 19, 1411]], 0xbf6e71);
            b.Box(x + 10, 1408, 68, 24, 8, 0xf3b666, Plum, 4);
            b.Line([[x + 20, 1416], [x + 56, 1416]], 0xffe4ae, 4);
        }
        b.Fill([[-55, 1309],
            [-69, 951],
            [-72, 893, -55, 879, -1, 883],
            [82, 879, 88, 952, 104, 1001],
            [140, 1282]], 0x974658, Plum, 7);
        b.Fill([[-55, 1196],
            [-60, 948],
            [-61, 887, -54, 886, -11, 891],
            [25, 914, 28, 973, 16, 1022],
            [-18, 1141]], 0xd38077);
        b.Line([[-41, 1156], [-46, 947], [-50, 908, -36, 898, -7, 903]], 0xffdaa6, 6);
        b.Box(-75, 867, 100, 47, 22, 0xd48e70, Plum, 6);
        b.Line([[-56, 880], [-49, 873, -26, 876]], 0xffdbac, 6);
        b.Box(-62, 1269, 1118, 84, 34, 0x733849, Plum, 7);
        b.Box(-57, 1282, 1108, 53, 24, 0xad5c61);
        b.Line([[-39, 1317], [0, 1324, 39, 1324], [979, 1324], [1020, 1324, 1036, 1314]], 0xffc485, 5);
        // The mattress has a rolled seam above the narrower wooden rail.
        b.Box(-48, 1163, 1095, 135, 45, 0xb794ab, Plum, 6);
        b.Box(-44, 1169, 1085, 110, 40, 0xfff1e4);
        b.Fill([[-38, 1223],
            [73, 1281, 245, 1245, 397, 1227],
            [564, 1213],
            [516, 1261],
            [313, 1265, 141, 1292, 12, 1265],
            [-15, 1261, -37, 1248, -38, 1223]], 0xeccece);
        b.Line([[-31, 1246], [42, 1277, 201, 1265, 312, 1255], [361, 1251, 409, 1255, 459, 1258]], 0xb4899c, 4);
        b.Line([[-21, 1244], [30, 1260, 119, 1259, 176, 1256]], 0xfffbef, 5);
        // The far cheek sinks into a small pillow, above the mattress seam.
        g.PushTransform(new MatrixTransform(.79, 0, 0, .74, 4, 311));
        b.Fill([[-16, 1201],
            [-33, 1185, 1, 1154, 3, 1136],
            [-28, 1078, -52, 1000, -34, 960],
            [-61, 908, -32, 898, 16, 910],
            [118, 864, 377, 911, 535, 1049],
            [589, 1086, 602, 1196, 561, 1224],
            [510, 1252, 397, 1202, 301, 1229],
            [178, 1261, 97, 1255, 42, 1217],
            [7, 1225, -11, 1227, -16, 1201]], 0xfff5e9, Plum, 6);
        b.Fill([[-29, 957],
            [-4, 990, 21, 1031, 67, 1058],
            [145, 1094, 333, 1084, 434, 1071],
            [580, 1085, 578, 1208, 509, 1216],
            [384, 1197, 271, 1233, 207, 1239],
            [133, 1245, 89, 1235, 43, 1209],
            [15, 1219, 0, 1217, -11, 1203],
            [3, 1191, 31, 1187, 59, 1172],
            [27, 1177, 12, 1168, 9, 1154],
            [69, 1152, 113, 1161, 140, 1181],
            [49, 1122, -5, 1072, -29, 957]], 0xe5c0cc);
        b.Fill([[20, 957],
            [141, 1010, 411, 1001, 534, 1076],
            [552, 1198],
            [323, 1193, 299, 1190, 178, 1161],
            [86, 1139, 56, 1032, 20, 957]], 0xb988a5);
        b.Line([[-27, 927],
            [-20, 976, -2, 1061, 68, 1123],
            [129, 1182, 254, 1210, 392, 1188]], 0xe79199, 7);
        b.Line([[-24, 934], [-7, 982, 0, 1053, 66, 1113]], 0xfffcf1, 5);
        b.Line([[9, 1142], [36, 1151, 52, 1151]], 0x9f697d, 4);
        b.Line([[0, 1198], [29, 1183, 71, 1188]], 0xa2657a, 4);
        g.Pop();
    }

    private static void Quilt(DrawingContext g, double rise)
    {
        var b = new Canvas(g);
        // The duvet follows the shoulder, waist, hip, curled legs and toes.
        // Let the upper hem travel with the chest and pin the hanging folds.
        double top = rise * .7;
        const int edge = 0x64384a;
        b.Fill([[479, 1016 - top],
            [497, 965 - top, 537, 965 - top, 581, 996 - top],
            [632, 1030 - top, 647, 997, 690, 990],
            [752, 972, 798, 1034, 821, 1042],
            [858, 1055, 883, 1061, 913, 1038],
            [960, 1001, 981, 1035, 1003, 1072],
            [1021, 1095, 1046, 1104, 1047, 1158],
            [1048, 1195, 1056, 1237, 1069, 1266],
            [1076, 1291, 1059, 1309, 1036, 1296],
            [1015, 1286, 1002, 1287, 978, 1304],
            [954, 1320, 907, 1314, 890, 1296],
            [866, 1269, 853, 1298, 821, 1301],
            [770, 1306, 756, 1273, 716, 1293],
            [642, 1327, 590, 1278, 550, 1299],
            [513, 1321, 450, 1334, 438, 1306],
            [466, 1182, 445, 1113, 466, 1016 - top]],
               0xf7a5a9, edge, 6);
        b.Fill([[492, 994 - top],
            [539, 957 - top, 573, 1010 - top, 620, 1016 - top],
            [645, 1020, 686, 978, 729, 995],
            [769, 1000, 784, 1030, 820, 1047],
            [875, 1073, 906, 1058, 932, 1031],
            [967, 1007, 979, 1052, 1005, 1082],
            [965, 1055, 934, 1074, 900, 1088],
            [835, 1114, 784, 1039, 728, 1040],
            [691, 1039, 669, 1085, 627, 1071],
            [585, 1057, 546, 1006, 492, 994 - top]], 0xffccd0);
        b.Fill([[512, 1007 - top],
            [556, 1002 - top, 573, 1026 - top, 599, 1033 - top],
            [546, 1028 - top, 560, 1062, 522, 1081]], 0xffe0da);
        b.Fill([[640, 1026], [669, 1018, 694, 990, 735, 1006], [691, 1002, 685, 1032, 640, 1026]], 0xffeee1);
        b.Fill([[891, 1066], [919, 1058, 938, 1020, 968, 1042], [944, 1036, 926, 1069, 891, 1066]], 0xffede4);
        // Tension lines run diagonally over the knees. Extending each
        // valley to the lower edge gives the hanging fabric its depth.
        b.Fill([[440, 1238],
            [551, 1257, 556, 1118, 659, 1080],
            [616, 1105, 596, 1150, 595, 1193],
            [634, 1143, 700, 1131, 747, 1077],
            [719, 1137, 683, 1132, 658, 1190],
            [698, 1170, 744, 1188, 776, 1153],
            [803, 1121, 792, 1087, 824, 1078],
            [806, 1101, 813, 1135, 789, 1173],
            [847, 1148, 879, 1181, 926, 1145],
            [950, 1126, 957, 1095, 973, 1086],
            [955, 1133, 966, 1157, 939, 1191],
            [1015, 1173, 1023, 1108, 1037, 1132],
            [1047, 1174, 1048, 1232, 1064, 1267],
            [1073, 1289, 1055, 1304, 1039, 1292],
            [1005, 1277, 986, 1293, 973, 1303],
            [938, 1314, 911, 1310, 892, 1291],
            [865, 1265, 850, 1290, 821, 1296],
            [775, 1303, 752, 1266, 714, 1288],
            [643, 1324, 584, 1270, 544, 1295],
            [492, 1322, 452, 1314, 448, 1304]], 0xe38391);
        b.Fill([[548, 1292],
            [618, 1258, 579, 1188, 657, 1152],
            [609, 1203, 630, 1273, 651, 1301],
            [599, 1294, 571, 1279, 548, 1292]], 0xc35d78);
        b.Fill([[717, 1287],
            [771, 1259, 741, 1181, 803, 1133],
            [773, 1201, 798, 1243, 773, 1285],
            [751, 1271, 731, 1280, 717, 1287]], 0xc55f7b);
        b.Fill([[871, 1281],
            [929, 1271, 913, 1200, 970, 1144],
            [939, 1218, 963, 1259, 931, 1303],
            [900, 1301, 899, 1282, 871, 1281]], 0xca667e);
        b.Fill([[968, 1302],
            [1006, 1276, 1011, 1229, 1000, 1202],
            [1035, 1231, 1018, 1261, 1044, 1296],
            [1007, 1278, 999, 1283, 968, 1302]], 0xb75978);
        b.Line([[500, 1271],
            [560, 1234, 617, 1295, 682, 1271],
            [738, 1249, 766, 1253, 800, 1267],
            [841, 1283, 846, 1245, 882, 1259],
            [938, 1304, 973, 1265, 993, 1257],
            [1016, 1247, 1034, 1251, 1057, 1264]], 0xffdfc3, 7);
        b.Line([[532, 1274], [590, 1265, 628, 1305, 700, 1273], [732, 1257, 768, 1265, 791, 1275]],
               0xfff1da, 3);
        b.Blossom(617, 1049 - top, 18, 0.2);
        b.Blossom(731, 1100, 26, -0.3);
        b.Blossom(854, 1122, 16, 0.3);
        b.Blossom(978, 1101, 20, 0.5);
        b.Blossom(680, 1212, 16, 0.45);
        b.Blossom(861, 1211, 24, 0.25);
        b.Blossom(986, 1209, 12, 0.1);
        b.Star(575, 1158 - top, 13, 0xffefc0);
        b.Star(758, 1048, 10, 0xfffcde);
        b.Star(917, 1095, 12, 0xfff8da);
        b.Star(727, 1172, 11, 0xfffcde);
        // Turned hem wraps over the bent arm and falls past the mattress.
        g.PushTransform(new MatrixTransform(.824, 0, 0, 1, 97, 0));
        b.Fill([[465, 982 - rise],
            [503, 951 - rise, 565, 971 - rise, 576, 1015 - rise],
            [592, 1078, 533, 1127, 526, 1172],
            [522, 1210, 536, 1269, 496, 1304],
            [453, 1338, 385, 1319, 371, 1294],
            [350, 1251, 418, 1214, 431, 1173],
            [462, 1112, 414, 1066, 435, 1017 - rise],
            [444, 994 - rise, 450, 990 - rise, 465, 982 - rise]],
               0xfff5df, edge, 6);
        b.Fill([[445, 1011 - rise],
            [469, 967 - rise, 539, 951 - rise, 568, 1011 - rise],
            [529, 978 - rise, 471, 1002 - rise, 449, 1065]], 0xfffef5);
        b.Fill([[439, 1054],
            [440, 1122, 493, 1146, 448, 1210],
            [425, 1244, 422, 1309, 486, 1304],
            [448, 1328, 392, 1318, 374, 1288],
            [356, 1255, 418, 1224, 435, 1176],
            [464, 1112, 431, 1097, 439, 1054]], 0xe2bdc8);
        b.Line([[489, 986 - rise],
            [603, 993 - rise, 495, 1125, 498, 1170],
            [501, 1222, 503, 1252, 470, 1297]], 0xe9969c, 9);
        b.Line([[505, 989 - rise],
            [607, 1010 - rise, 506, 1125, 510, 1178],
            [510, 1213, 516, 1258, 478, 1301]], 0xf1b97f, 4);
        b.Line([[392, 1261], [410, 1236, 435, 1232]], 0xbd7c8d, 4);
        g.Pop();
    }
}
