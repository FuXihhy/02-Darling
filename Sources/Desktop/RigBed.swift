import CoreGraphics

/// The sleeper lies between the pillow and the quilt. The side rail and
/// pillow stay planted while the shoulder lifts the top of the duvet.
@MainActor enum BedArt {
    private struct Canvas {
        let g:CGContext
        let plum=0x422334
        init(_ g:CGContext) {
            self.g=g
            g.setLineJoin(.round)
            g.setLineCap(.round)
        }
        func ink(_ v:Int)->CGColor {
            CGColor(srgbRed:CGFloat(v>>16)/255,green:CGFloat((v>>8)&255)/255,
                    blue:CGFloat(v&255)/255,alpha:1)
        }
        func path(_ points:[[CGFloat]])->CGPath {
            let p=CGMutablePath()
            for (i,a) in points.enumerated() {
                let z=CGPoint(x:a[a.count-2],y:a[a.count-1])
                if i==0 {p.move(to:z)}
                else if a.count==6 {p.addCurve(to:z,control1:.init(x:a[0],y:a[1]),control2:.init(x:a[2],y:a[3]))}
                else if a.count==4 {p.addQuadCurve(to:z,control:.init(x:a[0],y:a[1]))}
                else {p.addLine(to:z)}
            }
            return p
        }
        func paint(_ p:CGPath,_ color:Int,_ outline:Int?=nil,_ width:CGFloat=5) {
            g.addPath(p);g.closePath()
            g.setFillColor(ink(color))
            if let outline {
                g.setLineWidth(width);g.setStrokeColor(ink(outline))
                g.drawPath(using:.fillStroke)
            } else {g.fillPath()}
        }
        func fill(_ points:[[CGFloat]],_ color:Int,_ edge:Int?=nil,_ width:CGFloat=5) {
            paint(path(points),color,edge,width)
        }
        func line(_ points:[[CGFloat]],_ color:Int,_ width:CGFloat) {
            g.addPath(path(points))
            g.setStrokeColor(ink(color));g.setLineWidth(width);g.strokePath()
        }
        func box(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ radius:CGFloat,
                 _ color:Int,_ edge:Int?=nil,_ width:CGFloat=5) {
            paint(CGPath(roundedRect:.init(x:x,y:y,width:w,height:h),cornerWidth:radius,
                         cornerHeight:radius,transform:nil),color,edge,width)
        }
        func blossom(_ x:CGFloat,_ y:CGFloat,_ radius:CGFloat,_ angle:CGFloat) {
            g.saveGState();defer{g.restoreGState()}
            g.translateBy(x:x,y:y);g.rotate(by:angle)
            g.scaleBy(x:radius/24,y:radius/24)
            for _ in 0..<5 {
                fill([[0,-2],[-10,-10,-11,-23,-3,-23],[0,-21],[3,-23],
                      [11,-23,10,-10,0,-2]],0xfff6df)
                g.rotate(by:2 * .pi/5)
            }
            box(-4,-4,8,8,4,0xe98379)
        }
        func star(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ color:Int) {
            g.saveGState();g.translateBy(x:x,y:y);g.scaleBy(x:r/20,y:r/20)
            fill([[0,-24],[3,-4,18,0],[4,2,0,24],[-4,3,-18,0],[-4,-3,0,-24]],color)
            g.restoreGState()
        }
    }

    static func behind(_ g:CGContext) {
        g.saveGState();defer{g.restoreGState()}
        let b=Canvas(g)
        // Lacquered feet and the padded headboard.
        for x:CGFloat in [2,932] {
            b.fill([[x,1320],[x+87,1320],[x+75,1421],[x+67,1440,x+22,1440,x+16,1421]],
                   0x763f4a,b.plum,6)
            b.fill([[x+10,1348],[x+28,1348],[x+32,1411],[x+19,1411]],0xbf6e71)
            b.box(x+10,1408,68,24,8,0xf3b666,b.plum,4)
            b.line([[x+20,1416],[x+56,1416]],0xffe4ae,4)
        }
        b.fill([[-55,1309],[-69,951],[-72,893,-55,879,-1,883],
                [82,879,88,952,104,1001],[140,1282]],0x974658,b.plum,7)
        b.fill([[-55,1196],[-60,948],[-61,887,-54,886,-11,891],
                [25,914,28,973,16,1022],[-18,1141]],0xd38077)
        b.line([[-41,1156],[-46,947],[-50,908,-36,898,-7,903]],0xffdaa6,6)
        b.box(-75,867,100,47,22,0xd48e70,b.plum,6)
        b.line([[-56,880],[-49,873,-26,876]],0xffdbac,6)
        b.box(-62,1269,1118,84,34,0x733849,b.plum,7)
        b.box(-57,1282,1108,53,24,0xad5c61)
        b.line([[-39,1317],[0,1324,39,1324],[979,1324],[1020,1324,1036,1314]],0xffc485,5)
        // The mattress has a rolled seam above the narrower wooden rail.
        b.box(-48,1163,1095,135,45,0xb794ab,b.plum,6)
        b.box(-44,1169,1085,110,40,0xfff1e4)
        b.fill([[-38,1223],[73,1281,245,1245,397,1227],[564,1213],[516,1261],
                [313,1265,141,1292,12,1265],[-15,1261,-37,1248,-38,1223]],0xeccece)
        b.line([[-31,1246],[42,1277,201,1265,312,1255],[361,1251,409,1255,459,1258]],0xb4899c,4)
        b.line([[-21,1244],[30,1260,119,1259,176,1256]],0xfffbef,5)
        // The far cheek sinks into a small pillow, above the mattress seam.
        g.saveGState();g.translateBy(x:4,y:311);g.scaleBy(x:0.79,y:0.74)
        b.fill([[-16,1201],[-33,1185,1,1154,3,1136],
                [-28,1078,-52,1000,-34,960],[-61,908,-32,898,16,910],
                [118,864,377,911,535,1049],[589,1086,602,1196,561,1224],
                [510,1252,397,1202,301,1229],[178,1261,97,1255,42,1217],
                [7,1225,-11,1227,-16,1201]],0xfff5e9,b.plum,6)
        b.fill([[-29,957],[-4,990,21,1031,67,1058],[145,1094,333,1084,434,1071],
                [580,1085,578,1208,509,1216],[384,1197,271,1233,207,1239],
                [133,1245,89,1235,43,1209],[15,1219,0,1217,-11,1203],
                [3,1191,31,1187,59,1172],[27,1177,12,1168,9,1154],
                [69,1152,113,1161,140,1181],[49,1122,-5,1072,-29,957]],0xe5c0cc)
        b.fill([[20,957],[141,1010,411,1001,534,1076],[552,1198],
                [323,1193,299,1190,178,1161],[86,1139,56,1032,20,957]],0xb988a5)
        b.line([[-27,927],[-20,976,-2,1061,68,1123],
                [129,1182,254,1210,392,1188]],0xe79199,7)
        b.line([[-24,934],[-7,982,0,1053,66,1113]],0xfffcf1,5)
        b.line([[9,1142],[36,1151,52,1151]],0x9f697d,4)
        b.line([[0,1198],[29,1183,71,1188]],0xa2657a,4)
        g.restoreGState()
    }

    static func quilt(_ g:CGContext,breath:Double) {
        g.saveGState();defer{g.restoreGState()}
        let b=Canvas(g), rise=CGFloat(9*breath)
        // The duvet follows the shoulder, waist, hip, curled legs and toes.
        // Let the upper hem travel with the chest and pin the hanging folds.
        let top:CGFloat=rise*0.7
        let edge=0x64384a
        b.fill([[479,1016-top],[497,965-top,537,965-top,581,996-top],
                [632,1030-top,647,997,690,990],[752,972,798,1034,821,1042],
                [858,1055,883,1061,913,1038],[960,1001,981,1035,1003,1072],
                [1021,1095,1046,1104,1047,1158],[1048,1195,1056,1237,1069,1266],
                [1076,1291,1059,1309,1036,1296],[1015,1286,1002,1287,978,1304],
                [954,1320,907,1314,890,1296],[866,1269,853,1298,821,1301],
                [770,1306,756,1273,716,1293],[642,1327,590,1278,550,1299],
                [513,1321,450,1334,438,1306],[466,1182,445,1113,466,1016-top]],
               0xf7a5a9,edge,6)
        b.fill([[492,994-top],[539,957-top,573,1010-top,620,1016-top],
                [645,1020,686,978,729,995],[769,1000,784,1030,820,1047],
                [875,1073,906,1058,932,1031],[967,1007,979,1052,1005,1082],
                [965,1055,934,1074,900,1088],[835,1114,784,1039,728,1040],
                [691,1039,669,1085,627,1071],[585,1057,546,1006,492,994-top]],0xffccd0)
        b.fill([[512,1007-top],[556,1002-top,573,1026-top,599,1033-top],
                [546,1028-top,560,1062,522,1081]],0xffe0da)
        b.fill([[640,1026],[669,1018,694,990,735,1006],[691,1002,685,1032,640,1026]],0xffeee1)
        b.fill([[891,1066],[919,1058,938,1020,968,1042],[944,1036,926,1069,891,1066]],0xffede4)
        // Tension lines run diagonally over the knees. Extending each
        // valley to the lower edge gives the hanging fabric its depth.
        b.fill([[440,1238],[551,1257,556,1118,659,1080],
                [616,1105,596,1150,595,1193],[634,1143,700,1131,747,1077],
                [719,1137,683,1132,658,1190],[698,1170,744,1188,776,1153],
                [803,1121,792,1087,824,1078],[806,1101,813,1135,789,1173],
                [847,1148,879,1181,926,1145],[950,1126,957,1095,973,1086],
                [955,1133,966,1157,939,1191],[1015,1173,1023,1108,1037,1132],
                [1047,1174,1048,1232,1064,1267],[1073,1289,1055,1304,1039,1292],
                [1005,1277,986,1293,973,1303],[938,1314,911,1310,892,1291],
                [865,1265,850,1290,821,1296],[775,1303,752,1266,714,1288],
                [643,1324,584,1270,544,1295],[492,1322,452,1314,448,1304]],0xe38391)
        b.fill([[548,1292],[618,1258,579,1188,657,1152],
                [609,1203,630,1273,651,1301],[599,1294,571,1279,548,1292]],0xc35d78)
        b.fill([[717,1287],[771,1259,741,1181,803,1133],
                [773,1201,798,1243,773,1285],[751,1271,731,1280,717,1287]],0xc55f7b)
        b.fill([[871,1281],[929,1271,913,1200,970,1144],
                [939,1218,963,1259,931,1303],[900,1301,899,1282,871,1281]],0xca667e)
        b.fill([[968,1302],[1006,1276,1011,1229,1000,1202],
                [1035,1231,1018,1261,1044,1296],[1007,1278,999,1283,968,1302]],0xb75978)
        b.line([[500,1271],[560,1234,617,1295,682,1271],[738,1249,766,1253,800,1267],
                [841,1283,846,1245,882,1259],[938,1304,973,1265,993,1257],
                [1016,1247,1034,1251,1057,1264]],0xffdfc3,7)
        b.line([[532,1274],[590,1265,628,1305,700,1273],[732,1257,768,1265,791,1275]],
               0xfff1da,3)
        b.blossom(617,1049-top,18,0.2)
        b.blossom(731,1100,26,-0.3)
        b.blossom(854,1122,16,0.3)
        b.blossom(978,1101,20,0.5)
        b.blossom(680,1212,16,0.45)
        b.blossom(861,1211,24,0.25)
        b.blossom(986,1209,12,0.1)
        b.star(575,1158-top,13,0xffefc0)
        b.star(758,1048,10,0xfffcde)
        b.star(917,1095,12,0xfff8da)
        b.star(727,1172,11,0xfffcde)
        // Turned hem wraps over the bent arm and falls past the mattress.
        g.saveGState()
        g.translateBy(x:97,y:0);g.scaleBy(x:0.824,y:1)
        b.fill([[465,982-rise],[503,951-rise,565,971-rise,576,1015-rise],
                [592,1078,533,1127,526,1172],[522,1210,536,1269,496,1304],
                [453,1338,385,1319,371,1294],[350,1251,418,1214,431,1173],
                [462,1112,414,1066,435,1017-rise],[444,994-rise,450,990-rise,465,982-rise]],
               0xfff5df,edge,6)
        b.fill([[445,1011-rise],[469,967-rise,539,951-rise,568,1011-rise],
                [529,978-rise,471,1002-rise,449,1065]],0xfffef5)
        b.fill([[439,1054],[440,1122,493,1146,448,1210],
                [425,1244,422,1309,486,1304],[448,1328,392,1318,374,1288],
                [356,1255,418,1224,435,1176],[464,1112,431,1097,439,1054]],0xe2bdc8)
        b.line([[489,986-rise],[603,993-rise,495,1125,498,1170],
                [501,1222,503,1252,470,1297]],0xe9969c,9)
        b.line([[505,989-rise],[607,1010-rise,506,1125,510,1178],
                [510,1213,516,1258,478,1301]],0xf1b97f,4)
        b.line([[392,1261],[410,1236,435,1232]],0xbd7c8d,4)
        g.restoreGState()
    }
}
