import AVFoundation
import Foundation

enum SoundTheme: String, CaseIterable, Codable {
    case crystal = "琉璃"
    case retroArcade = "街机"
    case appleDynamic = "灵动"
    case modernBamboo = "竹韵"
    case minimalTap = "微触"
}

/// A single playback lane for synthesized cues and the system sound themes.
final class SoundService {
    static let shared = SoundService()

    private let sysSounds = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds"
    private let alertModern = "/System/Library/PrivateFrameworks/ToneLibrary.framework/Versions/A/Resources/AlertTones/Modern"
    private let classicSounds = "/System/Library/Sounds"

    private let sampleRate: Double = 44_100
    private let playQueue = DispatchQueue(label: "com.notchpulse.sound-player", qos: .userInteractive)
    // The playback queue owns players and the in-memory sound bank.
    private var bank: [PixelCue: Data] = [:]
    private var player: AVAudioPlayer?
    private var currentPriority = 0

    var volume: Float = 0.82
    var theme: SoundTheme = .crystal
    var enabled = true {
        didSet {
            if !enabled {
                playQueue.async { [weak self] in self?.player?.stop() }
            }
        }
    }
    var alertsOnly = false
    private(set) var lastPlayedDescription: String = "none"

    private init() {}

    func play(_ cue: PixelCue, preview: Bool = false) {
        guard cue.isAudible(enabled: enabled, alertsOnly: alertsOnly, preview: preview) else { return }
        let selected = theme
        let volume = self.volume
        playQueue.async { [weak self] in
            guard let self else { return }
            // Preview sounds may replace one another but never mask a real notification.
            let optional = preview || cue == .heart || cue == .star
            let priority = optional ? -1 : Self.priority(for: cue.rawValue)
            if self.player?.isPlaying == true {
                guard priority > self.currentPriority || (optional && self.currentPriority <= 0) else { return }
            }

            let next: AVAudioPlayer
            let gain: Float
            let description: String
            do {
                if selected == .crystal || cue == .heart || cue == .star {
                    let data = self.bank[cue] ?? self.crystalWav(cue)
                    self.bank[cue] = data
                    next = try AVAudioPlayer(data: data)
                    gain = volume
                    description = "crystal-\(cue.rawValue)"
                } else {
                    guard let file = self.soundFile(cue, theme: selected) else { return }
                    next = try AVAudioPlayer(contentsOf: file.url)
                    gain = volume * file.scale
                    description = "\(file.tag):\(file.url.lastPathComponent)"
                }
            } catch {
                return
            }
            next.volume = min(1, max(0, gain))
            guard next.prepareToPlay() else { return }
            self.player?.stop()
            guard next.play() else { return }
            self.currentPriority = priority
            self.player = next
            DispatchQueue.main.async {
                self.lastPlayedDescription = "\(description)@\(String(format: "%.2f", gain))"
            }
        }
    }

    private struct SoundFile {
        let url: URL
        let scale: Float
        let tag: String
    }

    private func soundFile(_ cue: PixelCue, theme: SoundTheme) -> SoundFile? {
        switch (theme, cue) {
        case (.crystal, _), (_, .heart), (_, .star): return nil
        case (.retroArcade, .expand):
            return retroSound(key: "expand", scale: 0.42)
        case (.appleDynamic, .expand):
            return firstExisting([
                "\(sysSounds)/system/head_gestures_partial_nod.caf",
                "\(sysSounds)/siri/jbl_begin_short.caf",
                "\(classicSounds)/Tink.aiff"
            ], scale: 0.45, tag: "expand")
        case (.modernBamboo, .expand):
            return firstExisting([
                "\(sysSounds)/system/mic_unmute.caf",
                "\(classicSounds)/Tink.aiff"
            ], scale: 0.45, tag: "expand")
        case (.minimalTap, .expand):
            return firstExisting([
                "\(sysSounds)/system/head_gestures_partial_nod.caf",
                "\(classicSounds)/Tink.aiff"
            ], scale: 0.35, tag: "expand")
        case (.retroArcade, .collapse):
            return retroSound(key: "collapse", scale: 0.34)
        case (.appleDynamic, .collapse):
            return firstExisting([
                "\(sysSounds)/system/head_gestures_partial_shake.caf",
                "\(classicSounds)/Pop.aiff"
            ], scale: 0.35, tag: "collapse")
        case (.modernBamboo, .collapse):
            return firstExisting([
                "\(sysSounds)/system/mic_mute.caf",
                "\(classicSounds)/Pop.aiff"
            ], scale: 0.35, tag: "collapse")
        case (.minimalTap, .collapse):
            return firstExisting([
                "\(sysSounds)/system/head_gestures_partial_shake.caf"
            ], scale: 0.25, tag: "collapse")
        case (.retroArcade, .click):
            return retroSound(key: "click", scale: 0.48)
        case (.appleDynamic, .click):
            return firstExisting([
                "\(sysSounds)/system/acknowledgment_sent.caf",
                "\(classicSounds)/Pop.aiff"
            ], scale: 0.60, tag: "click")
        case (.modernBamboo, .click):
            return firstExisting([
                "\(sysSounds)/system/SentMessage.caf",
                "\(classicSounds)/Pop.aiff"
            ], scale: 0.58, tag: "click")
        case (.minimalTap, .click):
            return firstExisting([
                "\(classicSounds)/Tink.aiff"
            ], scale: 0.45, tag: "click")
        case (.retroArcade, .stepDone):
            return retroSound(key: "coin", scale: 0.85)
        case (.appleDynamic, .stepDone):
            return firstExisting([
                "\(sysSounds)/siri/jbl_confirm.caf",
                "\(classicSounds)/Pop.aiff"
            ], scale: 0.85, tag: "stepDone")
        case (.modernBamboo, .stepDone):
            return firstExisting([
                "\(alertModern)/Bamboo.m4r",
                "\(classicSounds)/Pop.aiff"
            ], scale: 0.85, tag: "stepDone")
        case (.minimalTap, .stepDone):
            return firstExisting([
                "\(sysSounds)/system/acknowledgment_sent.caf",
                "\(classicSounds)/Pop.aiff"
            ], scale: 0.72, tag: "stepDone")
        case (.retroArcade, .taskCompleted):
            return retroSound(key: "stageClear", scale: 0.95)
        case (.appleDynamic, .taskCompleted):
            return firstExisting([
                "\(sysSounds)/system/payment_success.aif",
                "\(alertModern)/Complete.m4r",
                "\(classicSounds)/Glass.aiff"
            ], scale: 1.0, tag: "taskCompleted")
        case (.modernBamboo, .taskCompleted):
            return firstExisting([
                "\(alertModern)/Complete.m4r",
                "\(sysSounds)/system/payment_success.aif",
                "\(classicSounds)/Glass.aiff"
            ], scale: 1.0, tag: "taskCompleted")
        case (.minimalTap, .taskCompleted):
            return firstExisting([
                "\(classicSounds)/Glass.aiff"
            ], scale: 0.90, tag: "taskCompleted")
        case (.retroArcade, .approval):
            return retroSound(key: "questionBlock", scale: 0.95)
        case (.appleDynamic, .approval):
            return firstExisting([
                "\(sysSounds)/system/media_handoff.caf",
                "\(alertModern)/Note.m4r",
                "\(classicSounds)/Ping.aiff"
            ], scale: 1.0, tag: "approval")
        case (.modernBamboo, .approval):
            return firstExisting([
                "\(alertModern)/Note.m4r",
                "\(classicSounds)/Ping.aiff"
            ], scale: 1.0, tag: "approval")
        case (.minimalTap, .approval):
            return firstExisting([
                "\(classicSounds)/Ping.aiff"
            ], scale: 0.90, tag: "approval")
        case (.retroArcade, .allow):
            return retroSound(key: "powerUp", scale: 0.88)
        case (.appleDynamic, .allow):
            return firstExisting([
                "\(sysSounds)/siri/jbl_confirm.caf",
                "\(sysSounds)/system/payment_success.aif",
                "\(classicSounds)/Glass.aiff"
            ], scale: 0.90, tag: "allow")
        case (.modernBamboo, .allow):
            return firstExisting([
                "\(alertModern)/Popcorn.m4r",
                "\(classicSounds)/Glass.aiff"
            ], scale: 0.88, tag: "allow")
        case (.minimalTap, .allow):
            return firstExisting([
                "\(sysSounds)/system/head_gestures_double_nod.caf",
                "\(classicSounds)/Pop.aiff"
            ], scale: 0.82, tag: "allow")
        case (.retroArcade, .deny):
            return retroSound(key: "bump", scale: 0.82)
        case (.appleDynamic, .deny):
            return firstExisting([
                "\(sysSounds)/system/payment_failure.aif",
                "\(classicSounds)/Basso.aiff"
            ], scale: 0.88, tag: "deny")
        case (.modernBamboo, .deny):
            return firstExisting([
                "\(sysSounds)/siri/jbl_cancel.caf",
                "\(classicSounds)/Basso.aiff"
            ], scale: 0.85, tag: "deny")
        case (.minimalTap, .deny):
            return firstExisting([
                "\(sysSounds)/system/head_gestures_double_shake.caf",
                "\(classicSounds)/Basso.aiff"
            ], scale: 0.80, tag: "deny")
        }
    }

    private func retroSound(key: String, scale: Float) -> SoundFile? {
        guard let path = retroFile(for: key) else { return nil }
        return SoundFile(url: URL(fileURLWithPath: path), scale: scale, tag: "retro-\(key)")
    }

    private func firstExisting(_ paths: [String], scale: Float, tag: String) -> SoundFile? {
        guard let path = paths.first(where: { FileManager.default.fileExists(atPath: $0) }) else { return nil }
        return SoundFile(url: URL(fileURLWithPath: path), scale: scale, tag: tag)
    }

    static func priority(for tag: String) -> Int {
        switch tag {
        case "approval", "retro-questionBlock": return 3
        case "taskCompleted", "retro-stageClear", "allow", "retro-powerUp", "deny", "retro-bump": return 2
        case "stepDone", "retro-coin": return 1
        default: return 0
        }
    }

    // Short, non-looping UI sounds. The stepped fundamental provides the pixel
    // texture, with a quieter, bright transient for the glass edge.
    func crystalWav(_ cue: PixelCue) -> Data {
        func tap(_ pitch: Double, to end: Double? = nil, at start: Double = 0,
                 length: Double, gain: Double) -> ChipTone {
            ChipTone(freq: pitch, endFreq: end, start: start, duration: length,
                     gain: gain, wave: .glass, decayRate: 4.6)
        }

        let tones: [ChipTone]
        switch cue {
        case .expand:
            tones = [tap(470, to: 720, length: 0.105, gain: 0.14)]
        case .collapse:
            tones = [tap(510, to: 340, length: 0.080, gain: 0.12)]
        case .click:
            tones = [tap(810, to: 660, length: 0.055, gain: 0.16)]
        case .stepDone:
            tones = [tap(720, to: 860, length: 0.13, gain: 0.21)]
        case .taskCompleted:
            tones = [tap(590, length: 0.32, gain: 0.33),
                     tap(895, at: cue.accent, length: 0.42, gain: 0.30),
                     tap(448, at: cue.accent, length: 0.32, gain: 0.12)]
        case .approval:
            tones = [tap(760, to: 820, length: 0.16, gain: 0.36),
                     tap(760, to: 1010, at: cue.accent, length: 0.28, gain: 0.39)]
        case .allow:
            tones = [tap(560, to: 840, length: 0.19, gain: 0.27)]
        case .deny:
            tones = [tap(410, to: 275, length: 0.17, gain: 0.28)]
        case .heart:
            tones = [tap(408, to: 492, length: 0.22, gain: 0.23),
                     tap(515, to: 602, at: cue.accent, length: 0.32, gain: 0.25)]
        case .star:
            tones = [tap(464, to: 1280, length: 0.39, gain: 0.20),
                     tap(1240, at: cue.accent, length: 0.31, gain: 0.21)]
        }
        return renderChipWav(tones)
    }

    // MARK: - Authentic Original NES / 8-Bit Chiptune Synthesizer

    private enum ChipWave {
        case glass
        case pulse25   // Classic bright NES 25% duty cycle pulse
        case pulse50   // Warm hollow 50% square
        case pulse125  // Crisp snappy 12.5% pluck
        case triangle  // Iconic warm NES triangle bass
    }

    private struct ChipTone {
        let startFreq: Double
        let endFreq: Double
        let start: Double
        let duration: Double
        let gain: Double
        let wave: ChipWave
        let decayRate: Double

        init(
            freq: Double,
            endFreq: Double? = nil,
            start: Double,
            duration: Double,
            gain: Double = 0.28,
            wave: ChipWave = .pulse25,
            decayRate: Double = 5.0
        ) {
            self.startFreq = freq
            self.endFreq = endFreq ?? freq
            self.start = start
            self.duration = duration
            self.gain = gain
            self.wave = wave
            self.decayRate = decayRate
        }
    }

    private func retroFile(for key: String) -> String? {
        guard let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let cacheDir = cache.appendingPathComponent("NotchPulse/sfx-v2", isDirectory: true)
        let fileURL = cacheDir.appendingPathComponent("\(key).wav")
        if FileManager.default.isReadableFile(atPath: fileURL.path) { return fileURL.path }

        let clips: [String: [ChipTone]] = [
            // Pop-out jump sweep
            "expand": [
                ChipTone(freq: 330.0, endFreq: 740.0, start: 0.0, duration: 0.085, gain: 0.24, wave: .pulse25, decayRate: 4.5)
            ],
            // Pipe tuck-in downward sweep
            "collapse": [
                ChipTone(freq: 560.0, endFreq: 250.0, start: 0.0, duration: 0.075, gain: 0.20, wave: .pulse50, decayRate: 5.5)
            ],
            // Crisp UI blip
            "click": [
                ChipTone(freq: 783.99, start: 0.0, duration: 0.032, gain: 0.22, wave: .pulse125, decayRate: 6.0),
                ChipTone(freq: 1174.66, start: 0.028, duration: 0.048, gain: 0.20, wave: .pulse25, decayRate: 6.5)
            ],
            // Crisp 8-bit Coin sparkle (step done!)
            "coin": [
                ChipTone(freq: 987.77, start: 0.00, duration: 0.068, gain: 0.28, wave: .pulse25, decayRate: 2.0),   // B5
                ChipTone(freq: 1318.51, start: 0.065, duration: 0.26, gain: 0.30, wave: .pulse25, decayRate: 6.2),  // E6
                ChipTone(freq: 659.25, start: 0.065, duration: 0.16, gain: 0.14, wave: .triangle, decayRate: 5.0)
            ],
            // Joyful 8-bit Stage Clear / 1-Up style fanfare (task completed!)
            "stageClear": [
                ChipTone(freq: 659.25, start: 0.00, duration: 0.072, gain: 0.26, wave: .pulse25, decayRate: 3.0),   // E5
                ChipTone(freq: 783.99, start: 0.070, duration: 0.072, gain: 0.26, wave: .pulse25, decayRate: 3.0),  // G5
                ChipTone(freq: 1318.51, start: 0.140, duration: 0.072, gain: 0.28, wave: .pulse25, decayRate: 3.0), // E6
                ChipTone(freq: 1046.50, start: 0.210, duration: 0.072, gain: 0.28, wave: .pulse25, decayRate: 3.0), // C6
                ChipTone(freq: 1174.66, start: 0.280, duration: 0.072, gain: 0.28, wave: .pulse25, decayRate: 3.0), // D6
                ChipTone(freq: 1567.98, start: 0.350, duration: 0.28, gain: 0.32, wave: .pulse25, decayRate: 5.2),  // G6
                // Warm NES triangle bass foundation
                ChipTone(freq: 261.63, start: 0.00, duration: 0.14, gain: 0.20, wave: .triangle, decayRate: 3.5),
                ChipTone(freq: 392.00, start: 0.350, duration: 0.26, gain: 0.22, wave: .triangle, decayRate: 4.5)
            ],
            // Playful 8-bit Question Block / Item Pop alert (waiting for human!)
            "questionBlock": [
                ChipTone(freq: 523.25, start: 0.00, duration: 0.055, gain: 0.26, wave: .pulse25, decayRate: 3.2),   // C5
                ChipTone(freq: 659.25, start: 0.052, duration: 0.055, gain: 0.26, wave: .pulse25, decayRate: 3.2),  // E5
                ChipTone(freq: 783.99, start: 0.104, duration: 0.055, gain: 0.28, wave: .pulse25, decayRate: 3.2),  // G5
                ChipTone(freq: 1046.50, start: 0.156, duration: 0.10, gain: 0.30, wave: .pulse25, decayRate: 4.0),  // C6
                ChipTone(freq: 1318.51, start: 0.245, duration: 0.20, gain: 0.30, wave: .pulse125, decayRate: 5.5), // E6 sparkle
                ChipTone(freq: 329.63, start: 0.156, duration: 0.18, gain: 0.18, wave: .triangle, decayRate: 4.0)
            ],
            // Crisp rising Power-Up confirm (allow!)
            "powerUp": [
                ChipTone(freq: 523.25, start: 0.00, duration: 0.045, gain: 0.25, wave: .pulse25, decayRate: 3.0),
                ChipTone(freq: 659.25, start: 0.042, duration: 0.045, gain: 0.25, wave: .pulse25, decayRate: 3.0),
                ChipTone(freq: 783.99, start: 0.084, duration: 0.045, gain: 0.27, wave: .pulse25, decayRate: 3.0),
                ChipTone(freq: 1046.50, start: 0.126, duration: 0.16, gain: 0.30, wave: .pulse25, decayRate: 5.5)
            ],
            // Playful low arcade Bump (deny!)
            "bump": [
                ChipTone(freq: 280.0, endFreq: 135.0, start: 0.0, duration: 0.12, gain: 0.28, wave: .pulse50, decayRate: 5.2),
                ChipTone(freq: 165.0, endFreq: 95.0, start: 0.02, duration: 0.11, gain: 0.24, wave: .triangle, decayRate: 4.8)
            ]
        ]

        guard let tones = clips[key] else { return nil }
        do {
            try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
            try renderChipWav(tones).write(to: fileURL, options: .atomic)
            return fileURL.path
        } catch {
            return nil
        }
    }

    private func renderChipWav(_ tones: [ChipTone]) -> Data {
        let totalDuration = (tones.map { $0.start + $0.duration }.max() ?? 0.2) + 0.03
        let frameCount = Int(totalDuration * sampleRate)
        var samples = [Double](repeating: 0.0, count: frameCount)

        for tone in tones {
            let startFrame = Int(tone.start * sampleRate)
            let durFrames = max(1, Int(tone.duration * sampleRate))
            let attackFrames = max(1, Int(0.0025 * sampleRate))
            var phase = 0.0

            for i in 0..<durFrames {
                let idx = startFrame + i
                guard idx < frameCount else { break }
                let progress = Double(i) / Double(durFrames)

                // Exponential frequency glide for lively arcade sweeps
                let freq: Double
                if tone.startFreq == tone.endFreq {
                    freq = tone.startFreq
                } else {
                    freq = tone.startFreq * pow(tone.endFreq / tone.startFreq, progress)
                }

                phase += freq / sampleRate
                if phase >= 1.0 { phase -= floor(phase) }

                let rawOsc: Double
                switch tone.wave {
                case .glass:
                    let angle = 2 * Double.pi * phase
                    let stepped = (sin(angle) * 16).rounded() / 16
                    let edge = sin(angle * 3) * 0.10 + sin(angle * 5) * 0.045
                    rawOsc = stepped * 0.79 + edge * exp(-progress * 9)
                case .pulse25:
                    rawOsc = phase < 0.25 ? 0.85 : -0.85
                case .pulse50:
                    rawOsc = phase < 0.50 ? 0.80 : -0.80
                case .pulse125:
                    rawOsc = phase < 0.125 ? 0.90 : -0.90
                case .triangle:
                    // Stepped 16-level NES-style triangle wave
                    let tri = 4.0 * abs(phase - 0.5) - 1.0
                    rawOsc = (tri * 8.0).rounded() / 8.0
                }

                let env: Double = i < attackFrames
                    ? Double(i) / Double(attackFrames)
                    : exp(-tone.decayRate * progress)

                let release = min(1, Double(durFrames - 1 - i) / Double(attackFrames))
                samples[idx] += rawOsc * env * release * tone.gain
            }
        }

        // Gentle 1-pole low-pass filter (~6.5 kHz) to polish harsh square aliasing while keeping crisp retro bite
        var filtered = [Double](repeating: 0.0, count: frameCount)
        let alpha = 0.42
        var prev = 0.0
        for i in 0..<frameCount {
            prev += alpha * (samples[i] - prev)
            filtered[i] = prev
        }

        var pcm = Data(capacity: frameCount * 2)
        for s in filtered {
            let clamped = max(-0.92, min(0.92, s))
            var int16 = Int16(clamped * Double(Int16.max)).littleEndian
            withUnsafeBytes(of: &int16) { pcm.append(contentsOf: $0) }
        }
        return wrapWavHeader(pcmData: pcm, sampleRate: UInt32(sampleRate), channels: 1, bitsPerSample: 16)
    }

    private func wrapWavHeader(pcmData: Data, sampleRate: UInt32, channels: UInt16, bitsPerSample: UInt16) -> Data {
        var data = Data()
        let byteRate = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)
        let dataSize = UInt32(pcmData.count)
        let chunkSize = 36 + dataSize

        func appendU32(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        func appendU16(_ v: UInt16) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }

        data.append(contentsOf: "RIFF".utf8)
        appendU32(chunkSize)
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        appendU32(16)
        appendU16(1)
        appendU16(channels)
        appendU32(sampleRate)
        appendU32(byteRate)
        appendU16(blockAlign)
        appendU16(bitsPerSample)
        data.append(contentsOf: "data".utf8)
        appendU32(dataSize)
        data.append(pcmData)
        return data
    }
}
