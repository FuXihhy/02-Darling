import Foundation
import AppKit
import SwiftUI
import AVFoundation

/// Offline fixtures only. No AVAudioPlayer is started here.
@main
struct AmbienceChecks {
    @MainActor
    static func main() throws {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }
        try testDSP(directory)
        testFocus(directory)
        try testSettings(directory)
        if CommandLine.arguments.contains("--ui") { try renderControls(directory) }
        print("OK · no audible playback requested")
    }

    static func testDSP(_ directory: URL) throws {
        var ratios: [Double] = []
        var unique = Set<Data>()
        for scene in AmbientScene.allCases {
            let data = AmbientDSP.wave(scene)!
            let frames = 36 * AmbientDSP.rate
            precondition(data.count == 44 + 4*frames)
            precondition(unique.insert(data.prefix(4096)).inserted)
            let signal = data.dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
            var energy = 0.0
            var difference = 0.0
            var maximum = 0
            let left = stride(from: 0, to: signal.count, by: 2).map { Double(signal[$0]) }
            var previous = left.last!
            for sample in left {
                energy += sample * sample
                difference += (sample - previous) * (sample - previous)
                maximum = max(maximum, abs(Int(sample)))
                previous = sample
            }
            let rms = sqrt(energy / Double(frames)) / 32768
            let brightness = sqrt(difference / energy)
            let wrap = abs(left.last! - left.first!) / sqrt(difference / Double(frames))
            print(scene.rawValue, String(format: "rms %.4f  peak %d  brightness %.3f  seam %.3f", rms, maximum, brightness, wrap))
            precondition(rms > 0.012 && rms < 0.15 && maximum < 32700)
            precondition(wrap < 6)
            ratios.append(brightness)
            if scene == .white {
                let url = directory.appendingPathComponent("10.wav")
                try data.write(to: url)
                let wave = try AVAudioFile(forReading: url)
                precondition(wave.fileFormat.channelCount == 2)
                precondition(wave.fileFormat.sampleRate == Double(AmbientDSP.rate))
                precondition(wave.length == frames)
            }
        }
        precondition(ratios[0] > ratios[1] && ratios[1] > ratios[2])
    }

    @MainActor
    static func testFocus(_ directory: URL) {
        let t = Date()
        let config = directory.appendingPathComponent("ambience.json")
        precondition(AmbientStore.parseMinutes("  ４５ \n") == 45)
        precondition(AmbientStore.parseMinutes("240") == 240)
        for invalid in ["", "0", "241", "-1", "2.5", "10 分"] {
            precondition(AmbientStore.parseMinutes(invalid) == nil)
        }
        var completions = 0
        do {
            let clock = AmbientStore(directory: directory)
            clock.onFocusEnd = { completions += 1 }
            precondition(!clock.playing && !clock.focusing && !clock.paused && !clock.preparing)
            precondition(!FileManager.default.fileExists(atPath: config.path))
            precondition(clock.timeLabel == "25:00")
            clock.setFocusMinutes(999)
            precondition(clock.timeLabel == "4:00:00")
            clock.setFocusMinutes(45)
            clock.startFocus(now: t)
            clock.stopAll()
            clock.setFocusMinutes(60)
            precondition(clock.focusing && clock.preferences.focusMinutes == 45)
            clock.tick(now: t.addingTimeInterval(120.5))
            precondition(clock.timeLabel == "43:00")
            clock.pauseFocus(now: t.addingTimeInterval(300))
            clock.tick(now: t.addingTimeInterval(9000))
            precondition(clock.paused && !clock.focusing && clock.timeLabel == "40:00")
        }
        do {
            let clock = AmbientStore(directory: directory)
            precondition(clock.paused && clock.timeLabel == "40:00")
            clock.startFocus(now: t)
            precondition(clock.focusing)
        }
        do {
            let clock = AmbientStore(directory: directory)
            clock.onFocusEnd = { completions += 1 }
            precondition(clock.focusing)
            clock.tick(now: t.addingTimeInterval(2401))
            clock.tick(now: t.addingTimeInterval(5000))
            precondition(completions == 1 && !clock.paused && !clock.focusing && clock.focusComplete)
            precondition(clock.timeLabel == "00:00" && clock.remaining == 0)
            clock.startFocus(now: t)
            precondition(clock.timeLabel == "45:00" && !clock.focusComplete && clock.focusing)
            clock.endFocus()
            clock.setFocusMinutes(60)
            clock.startFocus(now: t)
            clock.endFocus()
            precondition(clock.timeLabel == "1:00:00" && !clock.focusComplete)
            clock.startFocus(now: t.addingTimeInterval(-5000))
        }
        do {
            let clock = AmbientStore(directory: directory)
            precondition(!clock.focusing && !clock.focusComplete && !clock.playing)
            precondition(completions == 1)
        }
        print("OK · custom duration, pause, resume, relaunch, completed 00:00, repeat, stale launch, stop")
    }

    @MainActor
    static func testSettings(_ directory: URL) throws {
        let first = directory.appendingPathComponent("2.WAV")
        try Data().write(to: first)
        let urls = AmbientStore.localTracks(in: [directory, first, URL(string:"https://example.org/test.mp3")!])
        precondition(urls.map(\.lastPathComponent) == ["2.WAV","10.wav"])
        do {
            let store = AmbientStore(directory: directory)
            store.setTrackList([urls[0]])
            store.setTrackList(urls + urls, append: true)
            precondition(store.preferences.tracks == urls && store.preferences.track == 0)
            store.setTrackList(urls, append: true)
            precondition(store.preferences.tracks == urls && store.audioMessage != nil)
            store.setTrackList([URL(string:"https://example.org/song.wav")!], append: true)
            precondition(store.preferences.tracks == urls)
            store.changeTrack(-1)
            precondition(store.trackName == "10" && store.audioMessage == nil)
            store.selectTrack(0)
            precondition(store.trackName == "2" && !store.playing)
            store.selectTrack(1)
            store.selectTrack(2)
            precondition(store.trackName == "10" && !store.playing)
            store.setRepeat(true)
            store.setNoiseLevel(0.21)
            store.setMusicLevel(0.38)
            store.setScene(.coast)
            store.setSleepMinutes(45)
            store.setFadeAfterFocus(true)
            store.flush()
            precondition(!store.soundActive && store.stopLabel == nil)
        }
        do {
            let store = AmbientStore(directory: directory)
            precondition(store.trackName == "10" && store.preferences.repeatOne && store.preferences.scene == .coast)
            precondition(store.preferences.sleepMinutes == 45 && store.preferences.fadeAfterFocus)
            precondition(store.preferences.musicLevel == 0.38 && store.preferences.noiseLevel == 0.21)
            precondition(!store.soundActive)
            store.changeTrack(1)
            precondition(store.trackName == "2")
            try FileManager.default.removeItem(at: first)
            store.toggleMusic() // missing file, fails before constructing a player
            precondition(!store.soundActive && store.audioMessage != nil)
            store.clearTracks()
            precondition(store.preferences.tracks.isEmpty)
        }
        let config = directory.appendingPathComponent("corrupt/ambience.json")
        try FileManager.default.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
        let invalid = Data("bad-json".utf8)
        try invalid.write(to: config)
        let store = AmbientStore(directory: config.deletingLastPathComponent())
        store.setSleepMinutes(30)
        precondition(store.fileWarning != nil)
        let readBack = try Data(contentsOf: config)
        precondition(readBack == invalid)
        print("OK · local playlist, append, deduplicate, direct select, missing file, silent restoration and corrupt data preservation")
    }

    @MainActor
    static func renderControls(_ directory: URL) throws {
        _ = NSApplication.shared
        let store = AmbientStore(directory: directory)
        let sound = NSHostingView(rootView: SoundPopover(store: store))
        let focus = NSHostingView(rootView: FocusPopover(store: store))
        func snapshot<V: View>(_ view: V,_ name:String) throws {
            let host=NSHostingView(rootView:view.background(Color(nsColor:.windowBackgroundColor)))
            let size=host.fittingSize
            precondition(size.width==350 && size.height<520)
            guard let path=ProcessInfo.processInfo.environment["DARLING_TEST_EXPORT"] else { return }
            let target=URL(fileURLWithPath:path,isDirectory:true)
            try FileManager.default.createDirectory(at:target,withIntermediateDirectories:true)
            let win=NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
            win.isReleasedWhenClosed=false
            win.contentView=host
            win.setContentSize(size)
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            let image=host.bitmapImageRepForCachingDisplay(in:host.bounds)!
            host.cacheDisplay(in:host.bounds,to:image)
            try image.representation(using:.png,properties:[:])!.write(to:target.appendingPathComponent(name+".png"))
            win.contentView=nil
            win.close()
        }
        try snapshot(SoundPopover(store:store),"sound-empty")
        store.setTrackList(["第一首","很长的歌名很长的歌名很长的歌名很长的歌名很长的歌名","第三首"].map{directory.appendingPathComponent($0+".mp3")})
        store.changeTrack(1)
        try snapshot(SoundPopover(store:store),"sound-playlist")
        let start=Date()
        store.setFocusMinutes(32)
        try snapshot(FocusPopover(store:store),"focus-custom")
        store.startFocus(now:start)
        store.tick(now:start.addingTimeInterval(301))
        try snapshot(FocusPopover(store:store),"focus-active")
        store.pauseFocus(now:start.addingTimeInterval(302))
        try snapshot(FocusPopover(store:store),"focus-paused")
        store.startFocus(now:start.addingTimeInterval(500))
        store.tick(now:start.addingTimeInterval(3000))
        precondition(store.timeLabel == "00:00" && store.focusComplete)
        try snapshot(FocusPopover(store:store),"focus-complete")
        store.endFocus()
        precondition(store.timeLabel == "32:00" && !store.focusComplete)
        for view in [sound as NSView,focus as NSView] {
            let size = view.fittingSize
            print("layout", size)
            precondition(size.width == 350 && size.height <= 490 && size.height >= 120)
        }
    }
}
