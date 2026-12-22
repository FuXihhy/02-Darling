import AppKit
import AVFoundation
import Combine
import CoreAudio
import UniformTypeIdentifiers

/// Only local settings and a wall-clock deadline survive a restart. Playback
/// itself always needs a new, explicit action from the user.
struct AmbientSettings: Codable {
    var scene = AmbientScene.rain
    var noiseLevel = 0.30
    var musicLevel = 0.24
    var tracks: [URL] = []
    var track = 0
    var repeatOne = false
    var sleepMinutes = 0
    var focusMinutes = 25
    var focusDeadline: Date?
    var pausedSeconds: TimeInterval?
    var fadeAfterFocus = false

    var valid: Bool {
        (0...1).contains(noiseLevel) && (0...1).contains(musicLevel)
            && [0, 10, 15, 30, 45, 60, 90, 120].contains(sleepMinutes)
            && (1...240).contains(focusMinutes)
            && (tracks.isEmpty ? track == 0 : tracks.indices.contains(track))
            && tracks.allSatisfy { $0.isFileURL && ($0.host ?? "").isEmpty }
            && (pausedSeconds.map { $0 > 0 && $0 <= Double(60*focusMinutes) } ?? true)
            && !(focusDeadline != nil && pausedSeconds != nil)
    }
}

@MainActor
final class AmbientStore: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var preferences = AmbientSettings()
    @Published private(set) var focusing = false
    @Published private(set) var playing = false
    @Published private(set) var timeLabel = "25:00"
    @Published private(set) var remaining = 1500
    @Published private(set) var preparing = false
    @Published private(set) var stopLabel: String?
    @Published private(set) var audioMessage: String?
    @Published private(set) var fileWarning: String?
    @Published private(set) var focusComplete = false
    var onFocusEnd: (() -> Void)?

    private let settingsFile: URL
    private var noisePlayer: AVAudioPlayer?
    private var musicPlayer: AVAudioPlayer?
    private var synthesis: Task<Data?, Never>?
    private var token = UUID()
    private var timer: Timer?
    private var sleepDeadline: Date?
    private var saveTimer: Timer?
    private var writeBlocked = false
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var deviceProperty = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    private var workspaceObservers: [NSObjectProtocol] = []
    private var quitObserver: NSObjectProtocol?

    var paused: Bool { preferences.pausedSeconds != nil }
    var hasNoise: Bool { noisePlayer != nil || preparing }
    var hasMusic: Bool { musicPlayer != nil }
    var soundActive: Bool { playing || preparing }
    var trackName: String {
        guard preferences.tracks.indices.contains(preferences.track) else { return "选择本地音乐" }
        return preferences.tracks[preferences.track].deletingPathExtension().lastPathComponent
    }

    init(directory: URL) {
        settingsFile = directory.appendingPathComponent("ambience.json")
        super.init()
        if FileManager.default.fileExists(atPath: settingsFile.path) {
            do {
                let saved = try JSONDecoder().decode(AmbientSettings.self, from: Data(contentsOf: settingsFile))
                guard saved.valid else { throw CocoaError(.fileReadCorruptFile) }
                preferences = saved
            } catch {
                writeBlocked = true
                fileWarning = "声音与专注设置读取失败，已保留原文件。本次更改仅在运行期间生效。"
            }
        }
        let now = Date()
        if let end = preferences.focusDeadline, end <= now {
            // A stale completion must not trigger a new celebration on launch.
            preferences.focusDeadline = nil
            save()
        }
        focusing = preferences.focusDeadline != nil
        tick(now: now)
        refreshTimer()
        let workspace = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspaceObservers.append(workspace.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.stopAll() }
            })
        }
        workspaceObservers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(now: Date()) }
        })
        quitObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stopAll()
                self?.flush()
            }
        }
    }

    deinit {
        timer?.invalidate()
        saveTimer?.invalidate()
        synthesis?.cancel()
        for observer in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        if let quitObserver { NotificationCenter.default.removeObserver(quitObserver) }
        if let deviceListener {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &deviceProperty, .main, deviceListener)
        }
    }

    private func save() {
        saveTimer?.invalidate()
        saveTimer = nil
        guard !writeBlocked else { return }
        do {
            let directory = settingsFile.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(preferences)
            try data.write(to: settingsFile, options: .atomic)
            fileWarning = nil
        } catch { fileWarning = "声音与专注设置保存失败，请检查可用空间和文件夹权限。" }
    }

    func flush() {
        if saveTimer != nil { save() }
    }

    private func saveAfterDrag() {
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.save() }
        }
    }

    private func refreshTimer() {
        if !focusing && sleepDeadline == nil {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            let clock = Timer(timeInterval: 0.5, repeats: true) { [weak self] timer in
                MainActor.assumeIsolated {
                    guard let self else { timer.invalidate(); return }
                    self.tick(now: Date())
                }
            }
            clock.tolerance = 0.08
            timer = clock
            RunLoop.main.add(clock, forMode: .common)
        }
    }

    static func format(_ seconds: Int) -> String {
        let n = max(0, seconds)
        if n >= 3600 { return String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) }
        return String(format: "%02d:%02d", n / 60, n % 60)
    }

    static func parseMinutes(_ input: String) -> Int? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? trimmed
        guard let value = Int(digits), (1...240).contains(value) else { return nil }
        return value
    }

    func tick(now: Date) {
        if let stop = sleepDeadline, stop <= now { fadeOut() }
        let newStop = sleepDeadline.map { Self.format(Int(ceil($0.timeIntervalSince(now)))) }
        if stopLabel != newStop { stopLabel = newStop }
        if let end = preferences.focusDeadline, end <= now {
            preferences.focusDeadline = nil
            focusing = false
            focusComplete = true
            if preferences.fadeAfterFocus { fadeOut() }
            save()
            refreshTimer()
            onFocusEnd?()
        }
        let left = preferences.focusDeadline?.timeIntervalSince(now) ?? preferences.pausedSeconds
        let limit = Double(60 * preferences.focusMinutes)
        let seconds = focusComplete ? 0 : Int(ceil(min(limit, max(0, left ?? limit))))
        if seconds != remaining { remaining = seconds }
        let label = Self.format(seconds)
        if label != timeLabel { timeLabel = label }
    }

    func setFocusMinutes(_ minutes: Int) {
        guard !focusing, !paused else { return }
        preferences.focusMinutes = min(240, max(1, minutes))
        focusComplete = false
        tick(now: Date())
        save()
    }

    func startFocus(now: Date = Date()) {
        guard !focusing else { return }
        let seconds = preferences.pausedSeconds ?? Double(60*preferences.focusMinutes)
        preferences.pausedSeconds = nil
        preferences.focusDeadline = now.addingTimeInterval(seconds)
        focusComplete = false
        focusing = true
        tick(now: now)
        refreshTimer()
        save()
    }

    func pauseFocus(now: Date = Date()) {
        guard let deadline = preferences.focusDeadline else { return }
        guard deadline > now else { tick(now: now); return }
        preferences.pausedSeconds = min(deadline.timeIntervalSince(now), Double(60*preferences.focusMinutes))
        preferences.focusDeadline = nil
        focusing = false
        tick(now: now)
        refreshTimer()
        save()
    }

    func endFocus() {
        preferences.focusDeadline = nil
        preferences.pausedSeconds = nil
        focusing = false
        focusComplete = false
        tick(now: Date())
        refreshTimer()
        save()
    }

    func setFadeAfterFocus(_ value: Bool) {
        preferences.fadeAfterFocus = value
        save()
    }

    func setSleepMinutes(_ value: Int) {
        guard [0, 10, 15, 30, 45, 60, 90, 120].contains(value) else { return }
        preferences.sleepMinutes = value
        sleepDeadline = nil
        stopLabel = nil
        updatePlayback()
        save()
    }

    private func updatePlayback() {
        playing = hasMusic || noisePlayer != nil
        if !playing {
            sleepDeadline = nil
            stopLabel = nil
            removeDeviceListener()
        } else {
            if sleepDeadline == nil, preferences.sleepMinutes > 0 {
                sleepDeadline = Date().addingTimeInterval(Double(preferences.sleepMinutes * 60))
                stopLabel = Self.format(preferences.sleepMinutes * 60)
            }
            if deviceListener == nil {
                let callback: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.playing else { return }
                        self.stopAll()
                        self.audioMessage = "音频设备已切换，播放已停止。"
                    }
                }
                let status = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &deviceProperty, .main, callback)
                if status == noErr { deviceListener = callback }
            }
        }
        refreshTimer()
    }

    private func removeDeviceListener() {
        guard let deviceListener else { return }
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &deviceProperty, .main, deviceListener)
        self.deviceListener = nil
    }

    private func retire(_ player: AVAudioPlayer?, immediately: Bool) {
        guard let player else { return }
        player.delegate = nil
        if immediately {
            player.stop()
        } else {
            player.setVolume(0, fadeDuration: 0.28)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { player.stop() }
        }
    }

    private func stopNoise(immediately: Bool) {
        token = UUID()
        synthesis?.cancel()
        synthesis = nil
        preparing = false
        retire(noisePlayer, immediately: immediately)
        noisePlayer = nil
    }

    private func fadeOut() {
        stopNoise(immediately: false)
        retire(musicPlayer, immediately: false)
        musicPlayer = nil
        updatePlayback()
    }

    /// Immediate silence. The independent focus clock is left untouched.
    func stopAll() {
        stopNoise(immediately: true)
        retire(musicPlayer, immediately: true)
        musicPlayer = nil
        updatePlayback()
    }

    private func player(_ audio: AVAudioPlayer, volume: Double, loops: Bool) throws -> AVAudioPlayer {
        audio.numberOfLoops = loops ? -1 : 0
        audio.volume = 0
        audio.delegate = self
        guard audio.prepareToPlay(), audio.play() else { throw CocoaError(.fileReadUnknown) }
        audio.setVolume(Float(volume), fadeDuration: 0.45)
        return audio
    }

    func setScene(_ value: AmbientScene) {
        guard value != preferences.scene else { return }
        preferences.scene = value
        save()
        if hasNoise { renderNoise() }
    }

    func toggleNoise() {
        if hasNoise { stopNoise(immediately: false); updatePlayback() }
        else { renderNoise() }
    }

    private func renderNoise() {
        audioMessage = nil
        synthesis?.cancel()
        let scene = preferences.scene
        let request = UUID()
        token = request
        preparing = true
        let work = Task.detached(priority: .userInitiated) { AmbientDSP.wave(scene) }
        synthesis = work
        Task { @MainActor [weak self] in
            let wav = await work.value
            guard let self, self.token == request else { return }
            self.synthesis = nil
            self.preparing = false
            self.retire(self.noisePlayer, immediately: false)
            self.noisePlayer = nil
            if let wav {
                do {
                    self.noisePlayer = try self.player(AVAudioPlayer(data: wav), volume: self.preferences.noiseLevel, loops: true)
                } catch { self.audioMessage = "环境音未能播放，请检查输出设备。" }
            }
            self.updatePlayback()
        }
    }

    func setNoiseLevel(_ level: Double) {
        preferences.noiseLevel = min(1, max(0, level))
        noisePlayer?.volume = Float(preferences.noiseLevel)
        saveAfterDrag()
    }

    func setMusicLevel(_ level: Double) {
        preferences.musicLevel = min(1, max(0, level))
        musicPlayer?.volume = Float(preferences.musicLevel)
        saveAfterDrag()
    }

    func chooseMusic() { pickMusic(append: false) }
    func appendMusic() { pickMusic(append: true) }

    private func pickMusic(append: Bool) {
        let dialog = NSOpenPanel()
        dialog.prompt = append ? "添加" : "选用"
        dialog.title = append ? "添加本地音乐或音乐文件夹" : "选择本地音乐或音乐文件夹"
        dialog.allowedContentTypes = [.audio, .folder]
        dialog.canChooseFiles = true
        dialog.canChooseDirectories = true
        dialog.allowsMultipleSelection = true
        guard dialog.runModal() == .OK else { return }
        setTrackList(Self.localTracks(in: dialog.urls), append: append)
    }

    static func localTracks(in selection: [URL]) -> [URL] {
        let manager = FileManager.default
        var urls: [URL] = []
        for url in selection where url.isFileURL && (url.host ?? "").isEmpty {
            var directory: ObjCBool = false
            guard manager.fileExists(atPath: url.path, isDirectory: &directory) else { continue }
            if directory.boolValue {
                urls += (try? manager.contentsOfDirectory(at: url, includingPropertiesForKeys: nil,
                                                        options: [.skipsHiddenFiles, .skipsPackageDescendants])) ?? []
            } else { urls.append(url) }
        }
        let extensions = Set(["aac","aif","aiff","caf","flac","m4a","mp3","wav","wave"])
        return Set(urls.map(\.standardizedFileURL).filter { extensions.contains($0.pathExtension.lowercased())
            && (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    func setTrackList(_ urls: [URL], append: Bool = false) {
        guard !urls.isEmpty, urls.allSatisfy({ $0.isFileURL && ($0.host ?? "").isEmpty }) else {
            audioMessage = "未找到可播放的本地音频。可选择 MP3、M4A、WAV、FLAC 等文件。"
            return
        }
        var existing = Set(append ? preferences.tracks : [])
        let additions = urls.filter { existing.insert($0).inserted }
        guard !additions.isEmpty else {
            audioMessage = "所选曲目已在播放列表中。"
            return
        }
        if !append { clearTracks() }
        audioMessage = nil
        preferences.tracks.append(contentsOf: additions)
        musicPlayer?.numberOfLoops = preferences.repeatOne || preferences.tracks.count == 1 ? -1 : 0
        save()
    }

    func clearTracks() {
        retire(musicPlayer, immediately: false)
        musicPlayer = nil
        audioMessage = nil
        preferences.tracks = []
        preferences.track = 0
        updatePlayback()
        save()
    }

    func toggleMusic() {
        if hasMusic {
            retire(musicPlayer, immediately: false)
            musicPlayer = nil
            updatePlayback()
        } else if preferences.tracks.isEmpty { chooseMusic() }
        else { playSelected() }
    }

    func setRepeat(_ value: Bool) {
        preferences.repeatOne = value
        musicPlayer?.numberOfLoops = value || preferences.tracks.count == 1 ? -1 : 0
        save()
    }

    func changeTrack(_ offset: Int) {
        let count = preferences.tracks.count
        guard count > 0 else { return }
        selectTrack((preferences.track + offset % count + count) % count)
    }

    func selectTrack(_ index: Int) {
        guard preferences.tracks.indices.contains(index) else { return }
        preferences.track = index
        audioMessage = nil
        if hasMusic { playSelected() }
        save()
    }

    private func playSelected() {
        guard preferences.tracks.indices.contains(preferences.track) else { return }
        retire(musicPlayer, immediately: false)
        musicPlayer = nil
        audioMessage = nil
        let url = preferences.tracks[preferences.track]
        let loops = preferences.repeatOne || preferences.tracks.count == 1
        do {
            guard url.isFileURL, FileManager.default.isReadableFile(atPath: url.path) else {
                throw CocoaError(.fileNoSuchFile)
            }
            musicPlayer = try player(AVAudioPlayer(contentsOf: url), volume: preferences.musicLevel, loops: loops)
        } catch { audioMessage = "无法播放所选音乐，文件可能已移动、受保护或格式不支持。" }
        updatePlayback()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in self?.finished(id, success: flag) }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in self?.finished(id, success: false) }
    }

    private func finished(_ id: ObjectIdentifier, success: Bool) {
        if musicPlayer.map(ObjectIdentifier.init) == id {
            if success { changeTrack(1); return }
            musicPlayer = nil
            audioMessage = "无法解码这首音乐，请切换曲目。"
        } else if noisePlayer.map(ObjectIdentifier.init) == id {
            noisePlayer = nil
            audioMessage = "环境音已中断，请重新播放。"
        }
        updatePlayback()
    }
}
