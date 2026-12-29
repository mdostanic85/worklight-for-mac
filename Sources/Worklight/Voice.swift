import AVFoundation
import SwiftUI

/// Speaking instead of typing in the chat. It records, and after Stop the words stand in the input field, ready to be checked and sent.
/// Everything happens on this Mac: the recording is deleted as soon as its text is there.
@MainActor @Observable
final class Voice {
    enum State { case off, asking, recording, writing }
    enum Problem { case denied, noMicrophone, missing, failed }

    private(set) var state = State.off
    var problem: Problem?
    /// How loud it was, from 0 to 1, about 16 times a second. The newest is last.
    private(set) var levels: [Float] = []
    private(set) var seconds = 0
    var busy: Bool { state == .recording || state == .writing }

    /// Gets the text when it is ready.
    @ObservationIgnored var heard: (String) -> Void = { _ in }
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var loudest: Float = -160
    /// Changes with every start and cancel, so a text that comes too late is thrown away.
    @ObservationIgnored private var turn = 0

    private static let file = FileManager.default.temporaryDirectory.appendingPathComponent("worklight-voice.wav")
    /// Below this, in decibels, nobody spoke. Whisper invents words when it hears only silence.
    private static let silence: Float = -50
    private static let longest = 600

    func start() {
        guard state == .off else { return }
        problem = nil
        guard Speech.ready else { return fail(.missing) }
        state = .asking; turn += 1
        let mine = turn
        Task {
            let allowed = await AVCaptureDevice.requestAccess(for: .audio)
            guard mine == turn, state == .asking else { return }
            guard allowed else { return fail(.denied) }
            guard AVCaptureDevice.default(for: .audio) != nil, let r = try? AVAudioRecorder(url: Self.file, settings: Speech.format) else { return fail(.noMicrophone) }
            r.isMeteringEnabled = true
            guard r.record() else { return fail(.noMicrophone) }
            recorder = r
            begin { r.updateMeters(); return (r.averagePower(forChannel: 0), r.currentTime) }
        }
    }

    private func begin(_ meter: @escaping () -> (Float, TimeInterval)) {
        levels = []; seconds = 0; loudest = -160
        withAnimation(.smooth(duration: 0.14)) { state = .recording }
        let t = Timer(timeInterval: 0.06, repeats: true) { [weak self] _ in MainActor.assumeIsolated {
            guard let self, self.state == .recording else { return }
            let (power, time) = meter()
            self.loudest = max(self.loudest, power)
            self.levels.append(max(0, min(1, (power + 50) / 40)))
            if self.levels.count > 200 { self.levels.removeFirst() }
            if Int(time) != self.seconds { self.seconds = Int(time) }
            if self.seconds >= Self.longest { self.stop() }
        } }
        RunLoop.main.add(t, forMode: .common); timer = t
    }

    /// Ends the recording and writes down what was said.
    func stop() {
        guard state == .recording else { return }
        quiet()
        guard loudest > Self.silence else { clean(); return nothing() }
        write()
    }

    /// Also for "Try again": the recording stays until its text is there.
    func write() {
        problem = nil; turn += 1
        let mine = turn
        withAnimation(.smooth(duration: 0.14)) { state = .writing }
        Task {
            let text = await Speech.text(of: Self.file, names: Speech.names(Store.shared.brief))
            guard mine == turn else { return }
            guard let text else { return fail(.failed) }
            clean()
            if text.isEmpty { nothing() } else { heard(text); withAnimation(.smooth(duration: 0.14)) { state = .off } }
        }
    }

    /// Throws the recording away.
    func cancel() {
        guard state != .off else { return }
        turn += 1; quiet(); clean()
        withAnimation(.smooth(duration: 0.14)) { state = .off }
    }

    /// The chat gets minimized. What was said until now is not lost.
    func leave() { if state == .asking { cancel() } else { stop() } }

    private func quiet() { timer?.invalidate(); timer = nil; recorder?.stop(); recorder = nil }
    private func clean() { try? FileManager.default.removeItem(at: Self.file) }
    private func fail(_ p: Problem) { withAnimation(.smooth(duration: 0.14)) { state = .off; problem = p } }
    private func nothing() {
        withAnimation(.smooth(duration: 0.14)) { state = .off }
        Store.shared.say(Store.shared.L("I did not hear anything. Check your microphone.", "Ništa se nije čulo. Proveri mikrofon."))
    }

    #if DEBUG
    /// A test speaks with a sound file (16 kHz, one channel) and not with the microphone.
    func pretend(_ wav: String) {
        cancel(); problem = nil
        guard (try? FileManager.default.copyItem(at: URL(fileURLWithPath: wav), to: Self.file)) != nil else { return fail(.noMicrophone) }
        let from = Date()
        begin { let t = Date().timeIntervalSince(from); return (Float(-34 + 14 * sin(t * 5) * cos(t * 1.7)), t) }
    }
    #endif
}

/// Turns speech into text with Whisper, on this Mac. It finds out the language by itself.
enum Speech {
    static let format: [String: Any] = [AVAudioFileTypeKey: kAudioFileWAVEType, AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false]

    static var tool: String? { ["/opt/homebrew/bin/whisper-cli", "/usr/local/bin/whisper-cli"].first { FileManager.default.isExecutableFile(atPath: $0) } }
    static var model: URL { Config.support.appendingPathComponent("models/ggml-large-v3-turbo.bin") }
    static var ready: Bool { tool != nil && FileManager.default.fileExists(atPath: model.path) }

    /// The text, empty when nobody spoke, or nil when it did not work.
    static func text(of wav: URL, names: [String]) async -> String? {
        guard let tool else { return nil }
        let first = await Shell.run(tool, ["-m", model.path, "-dl", "-f", wav.path])
        guard first.code == 0, let language = language(in: first.out) else { return nil }
        let out = wav.deletingPathExtension(), json = out.appendingPathExtension("json")
        defer { try? FileManager.default.removeItem(at: json) }
        let run = await Shell.run(tool, ["-m", model.path, "-l", language, "-np", "-sns", "-oj", "-of", out.path, "--prompt", hint(language, names), "-f", wav.path])
        guard run.code == 0, let data = try? Data(contentsOf: json) else { return nil }
        return read(data, language: language)
    }

    /// Whisper hears Serbian as Croatian or Bosnian now and then, and would then change the words.
    static func language(in log: String) -> String? {
        guard let l = log.firstMatch(of: #/auto-detected language: ([a-z]+)/#).map({ String($0.1) }) else { return nil }
        return ["hr", "bs"].contains(l) ? "sr" : l
    }

    /// Names that Whisper would write wrong. The Serbian sentence also keeps it in Latin letters and in the Serbian form of the words.
    static func hint(_ language: String, _ names: [String]) -> String {
        let all = (["Worklight", "Jira", "Discord", "Figma", "Confluence"] + names).joined(separator: ", ") + "."
        return language == "sr" ? "Takođe, proveri tiket u Jiri i poruke na Discordu, pa mi reci gde je dizajn u Figmi. " + all : all
    }

    static func names(_ b: Brief?) -> [String] {
        var seen: Set<String> = ["You", "Ti"]
        return Array(((b?.top?.items ?? []) + (b?.week?.items ?? [])).flatMap { $0.people ?? [] }.filter { seen.insert($0).inserted }.prefix(20))
    }

    static func read(_ data: Data, language: String) -> String? {
        struct Out: Decodable { struct Part: Decodable { var text: String }; var transcription: [Part] }
        // A letter can be cut in half between two parts, so broken bytes must not lose the whole text.
        guard let o = try? JSONDecoder().decode(Out.self, from: Data(String(decoding: data, as: UTF8.self).utf8)) else { return nil }
        let parts = o.transcription.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && $0.wholeMatch(of: #/[\[(*♪].*[\])*♪]/#) == nil } // [music]
        let text = parts.joined(separator: " ")
        return language == "sr" ? latin(text) : text
    }

    static func latin(_ t: String) -> String {
        let pairs: [Character: String] = ["а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "ђ": "đ", "е": "e", "ж": "ž", "з": "z", "и": "i", "ј": "j", "к": "k", "л": "l", "љ": "lj", "м": "m", "н": "n", "њ": "nj", "о": "o", "п": "p", "р": "r", "с": "s", "т": "t", "ћ": "ć", "у": "u", "ф": "f", "х": "h", "ц": "c", "ч": "č", "џ": "dž", "ш": "š"]
        return t.map { c in pairs[c] ?? c.lowercased().first.flatMap { pairs[$0] }?.capitalized ?? String(c) }.joined()
    }
}

// MARK: views

/// Starts the recording. It stands beside Send.
struct MicButton: View {
    @Environment(Store.self) private var store
    var body: some View {
        let voice = store.chat.voice, label = store.L("Speak instead of typing", "Govori umesto da kucaš")
        Button { voice.start() } label: {
            Hover { over in Image(systemName: "mic").font(.system(size: 17, weight: .medium)).foregroundStyle(over ? .white : C.mist).frame(width: 40, height: 40).background(Circle().fill(Color(0xC8D7FF, over ? 0.09 : 0))).contentShape(Circle()) }
        }
        .buttonStyle(Bare()).disabled(voice.state != .off).help(label).accessibilityLabel(label)
    }
}

/// Takes the place of the input field while it records, and while the words are written down.
struct VoiceRow: View {
    @Environment(Store.self) private var store
    var body: some View {
        let voice = store.chat.voice, writes = voice.state == .writing, drop = store.L("Throw the recording away", "Odbaci snimak"), stop = store.L("Stop and write it down", "Zaustavi i ispiši")
        HStack(spacing: 8) {
            Button { voice.cancel() } label: { Hover { over in Image(systemName: "xmark").font(.system(size: 14, weight: .medium)).foregroundStyle(over ? .white : C.mist).frame(width: 40, height: 40).background(Circle().fill(Color(0xC8D7FF, over ? 0.09 : 0))).contentShape(Circle()) } }
                .buttonStyle(Bare()).help(drop).accessibilityLabel(drop)
            if writes {
                HStack(spacing: 10) { Spinner(size: 18); Text(store.L("Writing down what you said", "Ispisujem šta si rekao")).font(F.text(16)).foregroundStyle(C.mist) }.frame(maxWidth: .infinity, alignment: .leading).transition(.opacity)
            } else {
                Wave(levels: voice.levels).frame(maxWidth: .infinity).frame(height: 28).accessibilityHidden(true)
                HStack(spacing: 8) { Circle().fill(C.coral).frame(width: 8, height: 8); Text(String(format: "%d:%02d", voice.seconds / 60, voice.seconds % 60)).font(F.text(15)).monospacedDigit().foregroundStyle(C.ink) }
                    .padding(.horizontal, 8).fixedSize().accessibilityElement(children: .ignore).accessibilityLabel(store.L("Recording", "Snimam"))
                Button { voice.stop() } label: { Image(systemName: "stop.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(C.dark).frame(width: 40, height: 40).background(Circle().fill(C.ice)).contentShape(Circle()) }
                    .buttonStyle(Bare()).keyboardShortcut(.defaultAction).help(stop).accessibilityLabel(stop)
            }
        }
        .frame(height: 40).padding(.vertical, 9)
    }

    /// The newest sound is on the right. Where there is no sound yet, there are only dots.
    struct Wave: View {
        var levels: [Float]
        var body: some View {
            Canvas { g, size in
                let step: CGFloat = 6, n = Int(size.width / step)
                for i in 0..<max(0, n) {
                    let k = levels.count - 1 - i, on = k >= 0, h = max(3, on ? CGFloat(levels[k]) * size.height : 3)
                    g.fill(Path(roundedRect: CGRect(x: size.width - CGFloat(i) * step - 3, y: (size.height - h) / 2, width: 3, height: h), cornerRadius: 1.5), with: .color(on ? C.ice : C.line.opacity(0.28)))
                }
            }
        }
    }
}

/// Why it does not record, and what helps.
struct VoiceProblem: View {
    var problem: Voice.Problem
    @Environment(Store.self) private var store
    var body: some View {
        let voice = store.chat.voice, close = { withAnimation(.smooth(duration: 0.14)) { voice.problem = nil } }
        switch problem {
        case .denied:
            Alert(kind: .warning, title: store.L("Worklight may not use the microphone", "Worklight ne sme da koristi mikrofon"), text: store.L("Turn it on in System Settings.", "Uključi ga u System Settings."), close: close) { Button(store.L("Open", "Otvori")) { Privacy.microphone() }.buttonStyle(.link2) }
        case .noMicrophone:
            Alert(kind: .warning, title: store.L("No microphone was found", "Mikrofon nije pronađen"), close: close) { Button(store.L("Try again", "Pokušaj ponovo")) { voice.start() }.buttonStyle(.link2) }
        case .missing:
            Alert(kind: .warning, title: store.L("Speech is not set up on this Mac", "Govor nije podešen na ovom Macu"), text: store.L("Worklight needs whisper-cpp and its language model.", "Worklight-u trebaju whisper-cpp i njegov jezički model."), close: close) { EmptyView() }
        case .failed:
            Alert(kind: .error, title: store.L("The text could not be written", "Tekst nije ispisan"), text: store.L("Your recording is still here.", "Snimak je sačuvan."), close: close) { Button(store.L("Try again", "Pokušaj ponovo")) { voice.write() }.buttonStyle(.link2) }
        }
    }
}

extension Privacy { static func microphone() { if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") { NSWorkspace.shared.open(u) } } }
