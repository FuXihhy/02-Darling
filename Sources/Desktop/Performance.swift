import AppKit
import SwiftUI

/// Durations are seconds. Settling down and getting up never count as sleep.
enum Nap {
    static let entry = 2.6
    static let rest = 31.5
    static let rise = 3.3
    static let wakingAt = entry + rest
    static let duration = wakingAt + rise
}

enum Routine: String, CaseIterable, Identifiable {
    case wink = "眨单眼", nod = "点点头", tilt = "侧耳听", shy = "脸红", pout = "鼓脸", sleepy = "打盹"
    case sweet = "转转糖", hop = "小跳", runLeft = "向左跑", run = "向右跑", cheer = "庆祝", music = "听音乐", stars = "看流星"
    case pat = "摸摸头", wake = "睡醒了", grumpyWake = "起床气"
    case taste = "尝尝糖", tiptoe = "踮脚张望", sneeze = "打喷嚏", butterfly = "追蝴蝶"
    case lifted = "拎起", land = "落地", look = "追视", busy = "思考", ask = "等你确认", upset = "受挫"
    var id: String { rawValue }
    static let additions: [Routine] = [.taste, .tiptoe, .sneeze, .butterfly]
    static let gallery: [Routine] = [.sweet,.wink,.tilt,.pout,.shy,.nod,.runLeft,.run,.sleepy,.cheer,.music,.stars,.hop,.pat] + additions
    var isRun:Bool {self == .run || self == .runLeft}
    var isWake: Bool {self == .wake || self == .grumpyWake}
    var icon: String {
        switch self {
        case .wink: "eye"; case .nod: "arrow.down"; case .tilt: "ear"; case .shy: "heart"; case .pout: "cloud"
        case .sleepy: "moon.zzz"; case .sweet: "circle.hexagongrid"; case .hop: "arrow.up"
        case .taste: "mouth"; case .tiptoe: "binoculars"; case .sneeze: "wind"; case .butterfly: "leaf"
        case .run,.runLeft: "figure.run"; case .pat:"hand.raised"; case .cheer: "party.popper"; case .music: "headphones"; case .stars: "sparkles"
        default: "sparkle"
        }
    }
    var duration: Double {
        switch self {
        case .wake: 2.65; case .grumpyWake: 2.95
        case .pat: 1.5
        case .taste: 3.45; case .tiptoe: 3.85; case .sneeze: 2.65; case .butterfly: 5.6
        case .wink: 0.68; case .nod: 1.2; case .hop: 0.95; case .cheer: 1.36; case .land: 0.39
        case .run,.runLeft: 4.45; case .music: 6.6; case .stars: 5.2; case .sleepy: Nap.duration; case .lifted: 3600; case .sweet: 3.2
        default: 2.3
        }
    }
}
enum HoverSchedule: String, CaseIterable {
    case time = "只说时间", title = "时间和标题", off = "不提日程"
}

enum Pace: String,CaseIterable { case still = "静态", calm = "安静", natural = "自然" }

// An in-memory impression of a recent visit. No daily score, stored history
// or timer; the same mood biases quiet idle gestures and deliberate replies.
struct PetMood {
    enum Feeling: CaseIterable {
        case happy, curious, drowsy, affectionate
        var favorites: [Routine] {
            switch self {
            case .happy: [.wink, .cheer, .hop, .sweet, .taste]
            case .curious: [.tilt, .tiptoe, .butterfly]
            case .drowsy: [.nod, .sleepy, .shy]
            case .affectionate: [.pat, .pout, .shy, .taste]
            }
        }
    }
    private var lastVisit: Double?
    private var fond = false
    mutating func visit(at time: Double, petting: Bool = false) {
        fond = petting || lastVisit.map { (0..<45).contains(time - $0) } == true
        lastVisit = time
    }
    func feeling(at time: Double, hour: Int = Calendar.current.component(.hour, from: Date())) -> Feeling {
        if let lastVisit, (0..<150).contains(time - lastVisit) {
            return fond && time - lastVisit < 75 ? .affectionate : .happy
        }
        return (6..<23).contains(hour) ? .curious : .drowsy
    }
}

@MainActor final class PetControls: ObservableObject {
    static let sizes:ClosedRange<Double> = 120...520
    static let defaultHeight:Double = 242
    private let prefs: UserDefaults
    private let changes = PassthroughSubject<Void,Never>()
    var changesPublisher: AnyPublisher<Void,Never> { changes.eraseToAnyPublisher() }
    @Published var height: Double { didSet { save(height,"height") } }
    @Published var orbitScale: Double {
        didSet {
            let clamped = orbitScale.isFinite ? max(0.55, min(1.2, orbitScale)) : 0.7
            if orbitScale != clamped {orbitScale = clamped; return}
            save(orbitScale, "orbitScale")
        }
    }
    @Published var inFront: Bool { didSet { save(inFront,"inFront") } }
    @Published var showMenuBarIcon: Bool { didSet { prefs.set(showMenuBarIcon, forKey:"showMenuBarIcon") } }
    @Published var hideFullScreen: Bool { didSet {save(hideFullScreen,"hideFullScreen")} }
    @Published var peekEnabled:Bool {didSet{save(peekEnabled,"peekEnabled")}}
    var edge:PeekEdge? {didSet{prefs.set(edge?.rawValue,forKey:"peekEdge")}}
    @Published var frozen: Bool { didSet { save(frozen,"frozen") } }
    @Published var hoverTalk: Bool { didSet { save(hoverTalk, "hoverTalk") } }
    @Published var hoverSchedule: HoverSchedule { didSet { save(hoverSchedule.rawValue, "hoverSchedule") } }
    @Published var breathing:Bool {didSet {save(breathing,"breathing")}}
    @Published var track: Bool { didSet { save(track,"track") } }
    @Published var snap: Bool { didSet { save(snap,"snap") } }
    @Published var pace: Pace { didSet { save(pace.rawValue,"pace") } }
    @Published var favorites: Set<Routine> { didSet { save(favorites.map(\.rawValue),"favorites") } }
    @Published var pass = false { didSet { changes.send() } }
    @Published var visible = true { didSet { changes.send() } }
    @Published var presenting = false { didSet { changes.send() } }
    @Published var focus = false { didSet { changes.send() } }
    @Published var audio = false
    @Published var now: Routine?
    @Published var showFavorites = false
    @Published var playlist = false
    @Published var extraDelay: Double { didSet { save(extraDelay,"delay") } }
    private(set) var start = 0.0
    private var queue: [Routine] = []
    private var idleAt = ProcessInfo.processInfo.systemUptime + 24
    private var blinkStart = -5.0
    private var blinkAt = ProcessInfo.processInfo.systemUptime + 2.7
    private var lastAuto: Routine?
    var mood = PetMood()
    var lastPosition: NSPoint? {
        get { (prefs.string(forKey:"petPosition")).map(NSPointFromString) }
        set { prefs.set(newValue.map(NSStringFromPoint), forKey:"petPosition") }
    }
    // Roll once per sleep, not once per display or redraw.
    private let chooseBed: () -> Int
    private(set) var inBed=false
    private let chooseGrumpy: () -> Bool
    private var lastWakeWasGrumpy = false
    private var wakeOnLanding = false
    private(set) var patSide=1.0
    init(_ defaults: UserDefaults, chooseGrumpy: @escaping () -> Bool = {Int.random(in:0..<4) == 0},
         chooseBed: @escaping () -> Int = {Int.random(in:0..<3)}) {
        self.chooseBed=chooseBed
        self.chooseGrumpy=chooseGrumpy
        prefs = defaults
        defaults.register(defaults:["inFront":true,"hoverTalk":true,"breathing":true,"hideFullScreen":true,"peekEnabled":true,"track":true,"height":Self.defaultHeight,"snap":true,"delay":35.0])
        height = min(Self.sizes.upperBound,max(Self.sizes.lowerBound,defaults.double(forKey:"height")))
        let scale = defaults.object(forKey:"orbitScale") as? Double ?? 0.7
        orbitScale = scale.isFinite ? max(0.55, min(1.2, scale)) : 0.7
        inFront = defaults.bool(forKey:"inFront")
        showMenuBarIcon = defaults.bool(forKey:"showMenuBarIcon")
        hideFullScreen = defaults.bool(forKey:"hideFullScreen")
        peekEnabled=defaults.bool(forKey:"peekEnabled")
        edge=PeekEdge(rawValue:defaults.string(forKey:"peekEdge") ?? "")
        frozen = defaults.bool(forKey:"frozen")
        hoverTalk = defaults.bool(forKey: "hoverTalk")
        hoverSchedule = HoverSchedule(rawValue: defaults.string(forKey: "hoverSchedule") ?? "") ?? .time
        breathing=defaults.bool(forKey:"breathing")
        track = defaults.bool(forKey:"track")
        snap = defaults.bool(forKey:"snap")
        pace = Pace(rawValue:defaults.string(forKey:"pace") ?? "") ?? .natural
        extraDelay = max(12,defaults.double(forKey:"delay"))
        favorites = Set((defaults.stringArray(forKey:"favorites") ?? []).compactMap { $0 == "原地跑" ? .run:Routine(rawValue:$0) })
    }
    func resize(_ value:Double) {
        guard value.isFinite else {return}
        let next=min(Self.sizes.upperBound,max(Self.sizes.lowerBound,value.rounded()))
        if next != height {height=next}
    }
    private func save(_ value:Any,_ key:String) { prefs.set(value,forKey:key);changes.send() }
    func sleeping(at time:Double) -> Bool {
        now == .sleepy && (Nap.entry..<Nap.wakingAt).contains(time-start)
    }
    var carriedAsleep:Bool {
        (now == .lifted && wakeOnLanding) || (now == .land && queue.first?.isWake == true)
    }
    private func wakeReaction() -> Routine {
        lastWakeWasGrumpy = !lastWakeWasGrumpy && chooseGrumpy()
        return lastWakeWasGrumpy ? .grumpyWake:.wake
    }
    // Preserve the requested action through one wake-up. Further input edits
    // the pending action instead of restarting the yawn over and over.
    func play(_ action: Routine?, at time:Double=ProcessInfo.processInfo.systemUptime,automatic:Bool=false,touchX:Double?=nil) {
        let asleep=sleeping(at:time)
        if automatic {
            let urgent = asleep && !playlist && (action == .ask || action == .upset)
            if (now != nil && !urgent) || focus || pace != .natural || presenting || !visible ||
                NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {return}
        }
        queue.removeAll();playlist=false
        guard let action else {
            wakeOnLanding=false
            begin(nil,at:time)
            return
        }
        if action == .lifted {
            // Mouse tracking has priority. Wait until the landing is complete.
            wakeOnLanding = asleep || (wakeOnLanding && now == .lifted)
            begin(.lifted,at:time)
            return
        }
        if action == .land {
            if wakeOnLanding {queue=[wakeReaction()]}
            wakeOnLanding=false
            begin(.land,at:time)
            return
        }
        wakeOnLanding=false
        if asleep && action == .sleepy {
            // A second tap on the moon prolongs a nap without reopening the eyes.
            begin(.sleepy,at:time-Nap.entry,extend:true)
            return
        }
        if action == .pat {
            patSide=(touchX ?? 520)<520 ? -1:1
            if touchX != nil { mood.visit(at: time, petting: true) }
        }
        queue=[action]
        startNext(at:time)
    }
    func playAll(at time:Double=ProcessInfo.processInfo.systemUptime) {
        let list=Routine.gallery.filter{!showFavorites || favorites.contains($0)}
        guard !list.isEmpty else { return }
        patSide=1;wakeOnLanding=false;queue=list;playlist=true
        startNext(at:time)
    }
    private func startNext(at time:Double) {
        if now?.isWake == true || (now == .sleepy && time-start >= Nap.wakingAt && time-start < Nap.duration) {
            return
        }
        if sleeping(at:time) {begin(wakeReaction(),at:time)}
        else {begin(queue.removeFirst(),at:time)}
    }
    private func begin(_ action:Routine?,at t:Double,extend:Bool=false) {
        if action == .sleepy {
            if !extend {inBed=chooseBed()<2}
        } else if action?.isWake != true {
            inBed=false
        }
        if now == .sleepy || now?.isWake == true {
            // A previously scheduled blink may be more than 30 seconds away.
            blinkStart=t-1
            blinkAt=t+Double.random(in:1.6...3.1)
        }
        start = t;now=action;idleAt=t+(action?.duration ?? 0)+extraDelay*Double.random(in:0.8...1.45)
        changes.send()
    }
    func tick(_ t:Double) {
        if let action = now, t-start>=action.duration {
            if queue.isEmpty { playlist=false;begin(nil,at:t) }
            else { begin(queue.removeFirst(),at:t) }
        }
        if t>=blinkAt {
            // Let deliberate facial expressions finish before an automatic blink.
            if let action=now, [.wink,.pat,.shy,.cheer,.upset,.sleepy,.wake,.grumpyWake,.sneeze,.taste].contains(action) {
                blinkAt=start+action.duration+Double.random(in:0.7...1.3)
            } else {
                blinkStart=t
                blinkAt=t+Double.random(in:2.9...6.8)
            }
        }
        if t>=idleAt && now == nil && edge == nil {
            let actions:[Routine]=[.wink,.tilt,.shy,.nod,.sweet,.sleepy,.pout,.taste,.tiptoe,.butterfly]
            let favored=mood.feeling(at:t).favorites
            let pick=(actions + actions.filter(favored.contains)).filter{$0 != lastAuto}.randomElement()
            idleAt=t+extraDelay;lastAuto=pick
            play(pick,at:t,automatic:true)
        }
    }
    func blink(_ t:Double) -> Double {
        guard pace != .still && now != .wink else {return 0}
        return LidMotion.blink.amount(t-blinkStart)
    }
    func isBlinking(_ t:Double)->Bool {
        t>blinkAt-0.105 || t-blinkStart < LidMotion.blink.duration+0.055
    }
}

/// Eyelid timing is independent of the duration of a head gesture.
struct LidMotion {
    let closing:Double, hold:Double, opening:Double
    static let blink=LidMotion(closing:0.050,hold:0.009,opening:0.088)
    static let wink=LidMotion(closing:0.075,hold:0.065,opening:0.130)
    var duration:Double {closing+hold+opening}
    func amount(_ t:Double) -> Double {
        guard t>=0 && t<duration else {return 0}
        let u=min(1,t/closing,(duration-t)/opening)
        return u*u*(3-2*u)
    }
}

import Combine

// A transient effect has no copy of the figure. Only the effect's clock
// and remaining opacity survive when its action is interrupted.
struct PetEffect {
    let routine: Routine
    var phase: Double
    var time: Double
    let side: Double
    var opacity: Double
    let bed: Double
}

struct PetPose {
    var routine:Routine?
    var phase:Double = 0
    var time:Double = 0
    var glance:CGPoint = .zero
    var blink:Double = 0
    var breathing:Bool = true
    var headset:Bool = false
    var audioMix:Double?
    var edge:PeekEdge?
    var leaving:Motion?
    var previousWeight=0.0
    var fadingEffects: [PetEffect] = []
    var lidAmount:Double { Motion(self).lids }
    var intensity:Double {
        if routine == .pat {return smooth(min(phase*8.3,(1-phase)*5.5))}
        if routine == .lifted { return min(1,phase*20000) }
        return smooth(min(phase*4,(1-phase)*4))
    }
    func smooth(_ x:Double)->Double { let v=max(0,min(1,x));return v*v*(3-2*v) }
    // 3.8 s per breath. Inhale slightly faster than exhale and come
    // to rest smoothly at both ends. Height follows the torso, feet stay put.
    static let period=3.8
    static let amplitude=13.0
    var carriedAsleep=false
    var sampledBreath:Double?
    var carry=CarryPose()
    var patSide=1.0
    var inBed=false
    var breath:Double {
        guard breathing else {return 0}
        if let sampledBreath {return sampledBreath}
        let u=time.truncatingRemainder(dividingBy:Self.period)/Self.period
        let phase=u<0.43 ? u/0.43:(1-u)/0.57
        return Self.amplitude*(1-cos(phase * .pi))*0.5
    }
    var dip:Double { routine == .land ? 29*sin(phase*2 * .pi)*pow(1-phase,2):0 }
}
