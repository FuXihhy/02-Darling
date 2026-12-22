import Foundation

enum AmbientScene: String, Codable, CaseIterable {
    case white = "白噪音", pink = "粉红噪音", brown = "棕色噪音"
    case rain = "细雨", coast = "流星海岸", forest = "初遇森林"
    case foliage = "鸟笼树影", spring = "樱花微风", cabin = "星际舷窗"
    case fire = "壁炉", cafe = "咖啡厅", paper = "绘本之夜"

    var icon: String {
        switch self {
        case .white, .pink, .brown: return "waveform"
        case .rain: return "cloud.rain"
        case .coast: return "water.waves"
        case .forest: return "tree"
        case .foliage: return "leaf"
        case .spring: return "wind"
        case .cabin: return "moon.stars"
        case .fire: return "flame"
        case .cafe: return "cup.and.saucer"
        case .paper: return "book"
        }
    }
}

/// Render off the main thread once per selection. A 1 s equal-power overlap
/// joins the tail to the first second. No continuous synthesis on the audio thread.
enum AmbientDSP {
    static let rate = 24_000

    private struct Wind {
        var seed: UInt64
        var white = 0.0, pink = 0.0, brown = 0.0, low = 0.0, soft = 0.0
        private var p0 = 0.0, p1 = 0.0, p2 = 0.0

        init(_ seed: UInt64) { self.seed = seed }

        mutating func next() -> Double {
            seed ^= seed << 13
            seed ^= seed >> 7
            seed ^= seed << 17
            return Double(seed >> 32) / 2_147_483_648.0 - 1
        }

        mutating func step() {
            white = next()
            p0 = 0.99765 * p0 + white * 0.0990460
            p1 = 0.963 * p1 + white * 0.2965164
            p2 = 0.57 * p2 + white * 1.0526913
            pink = (p0 + p1 + p2 + white * 0.1848) * 0.27
            brown = 0.995 * brown + white * 0.061
            low += 0.067 * (white - low)
            soft += 0.009 * (pink - soft)
        }
    }

    private static func channel(_ scene: AmbientScene, frames: Int, seed: UInt64) -> [Float] {
        var noise = Wind(seed)
        var samples = [Float](repeating: 0, count: frames)
        let dt = 1 / Double(rate)
        var tide = 0.0, drift = 0.0, pulse = 0.0, phase = 0.0
        var start = -2.0, frequency = 0.0, eventTime = 0.8
        for i in 0..<frames {
            if i & 8191 == 0, Task.isCancelled { return [] }
            let t = Double(i) * dt
            noise.step()
            // Slow movement is shared by both channels with independent detail.
            if i % 48 == 0 {
                tide = 0.52 + 0.32 * sin(0.73*t + sin(0.52*t)) + 0.16 * sin(1.44*t)
                drift = 0.55 + 0.32 * sin(0.58*t) + 0.13 * sin(2.9*t)
            }
            let signal: Double
            switch scene {
            case .white: signal = 0.135 * noise.white
            case .pink: signal = 0.14 * noise.pink
            case .brown: signal = 0.24 * noise.brown
            case .coast:
                let wash = tide * tide
                signal = (0.15 + wash * 0.34) * noise.brown + (noise.pink - noise.soft) * (0.02 + wash*0.16)
            case .rain, .paper:
                var base = noise.white * 0.046 + noise.pink * 0.065 + noise.low * 0.13
                if noise.white > 0.9994 {
                    pulse = 0.05 + abs(noise.next()) * 0.055
                    frequency = 1050 + noise.next() * 630
                }
                phase += 2 * .pi * dt * frequency
                pulse *= 0.992
                base += pulse * sin(phase)
                if scene == .paper {
                    if t >= eventTime {
                        start = t
                        eventTime += 7 + 3*noise.next()
                    }
                    let u = (t - start) * 1.7
                    let rustle = u < 1 ? sin(.pi * u) * (0.65 + 0.25 * cos(16*u)) : 0
                    base = base * 0.59 + rustle * (noise.white * 0.14 + noise.pink * 0.18)
                }
                signal = base
            case .forest, .foliage:
                if t >= eventTime {
                    start = t
                    eventTime += 5.5 + noise.next() * 3.3
                    frequency = 1950 + noise.next() * 590
                }
                let u = t - start
                let forest = scene == .forest
                var bed = (forest ? 0.31 : 0.19) * noise.low + noise.pink * (0.025 + 0.048 * drift)
                bed += (forest ? 0.09 : 0.18) * drift * noise.brown
                if u < 0.56 {
                    let part = u.truncatingRemainder(dividingBy: 0.28) / 0.28
                    let hz = frequency * (1 + 0.2 * sin(.pi * part) + 0.12 * part + 0.04 * sin(48*part))
                    phase += 2 * .pi * dt * hz
                    let env = sin(.pi * part)
                    bed += 0.041 * sin(phase) * env * env
                }
                signal = bed
            case .spring:
                signal = (noise.soft * 0.63 + noise.low * 0.22) * (0.32 + 0.68 * drift)
            case .cabin:
                let hum = sin(2 * .pi * 74 * t) + 0.45 * sin(2 * .pi * 111 * t + drift)
                signal = noise.brown * 0.145 + hum * (0.036 + 0.015 * drift) + noise.low * 0.055
            case .fire:
                if noise.white > 0.99977 { pulse = 0.12 + 0.20 * abs(noise.next()) }
                pulse *= 0.989
                signal = noise.brown * (0.13 + drift * 0.11) + noise.low * 0.15 + noise.white * pulse
            case .cafe:
                if t >= eventTime {
                    start = t
                    eventTime += 3.8 + noise.next() * 2.0
                    frequency = 1240 + noise.next() * 680
                }
                var bed = noise.low * 0.32 + noise.brown * 0.095 + noise.white * 0.045 * tide
                let u = t - start
                if u < 0.53 {
                    let phase = 2 * .pi * frequency * u
                    bed += 0.05 * exp(-15*u) * (sin(phase) + 0.45 * sin(1.55*phase))
                }
                signal = bed
            }
            samples[i] = Float(signal)
        }
        return samples
    }

    static func wave(_ scene: AmbientScene, seconds: Int = 36) -> Data? {
        let count = min(90, max(2, seconds)) * rate
        let left = channel(scene, frames: count + rate, seed: 0x12341AFF412)
        let right = channel(scene, frames: count + rate, seed: 0x9DD3252C634)
        guard !Task.isCancelled, left.count == count + rate, right.count == count + rate else { return nil }
        let bytes = count * 4
        var data = Data(capacity: 44 + bytes)
        func tag(_ value: String) { data.append(contentsOf: value.utf8) }
        func number<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        tag("RIFF"); number(UInt32(bytes + 36)); tag("WAVEfmt "); number(UInt32(16))
        number(UInt16(1)); number(UInt16(2)); number(UInt32(rate)); number(UInt32(rate*4))
        number(UInt16(4)); number(UInt16(16)); tag("data"); number(UInt32(bytes))
        var pcm = [Int16](repeating: 0, count: 2 * count)
        for i in 0..<count {
            if i & 8191 == 0, Task.isCancelled { return nil }
            var l = left[i], r = right[i]
            if i < rate {
                let x = Float(i) * .pi / (2 * Float(rate))
                let head = sin(x), tail = cos(x)
                l = left[count+i] * tail + l * head
                r = right[count+i] * tail + r * head
            }
            // Cross-feed the channels to keep a stable central image on headphones.
            pcm[2*i] = Int16(clamping: Int((l * 0.8 + r * 0.2) * 32767)).littleEndian
            pcm[2*i+1] = Int16(clamping: Int((r * 0.8 + l * 0.2) * 32767)).littleEndian
        }
        pcm.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
}
