import AVFoundation
import Observation
import Speech

/// Speaking instead of typing (V2-S4). Recognition runs on the device only: where German is
/// not available offline, DONNA says so instead of sending audio to Apple.
@MainActor
@Observable
final class SpeechInput {
    private(set) var isListening = false
    private(set) var text = ""
    private(set) var problem: String?

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var silence: Swift.Task<Void, Never>?

    func toggle() async {
        if isListening { stop() } else { await start() }
    }

    func start() async {
        problem = nil
        text = ""
        guard !TestEnvironment.isIsolated else { return }
        guard await Self.askForSpeech(), await AVCaptureDevice.requestAccess(for: .audio) else {
            problem = "DONNA darf Mikrofon oder Spracherkennung nicht benutzen. Erlauben kannst du das in den Systemeinstellungen."
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "de_DE")), recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            problem = "Die deutsche Spracherkennung ist auf diesem Gerät nicht geladen. Sie kommt mit, wenn du in den Tastatureinstellungen die Diktierfunktion für Deutsch einschaltest."
            return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        do {
            #if os(iOS)
            try AVAudioSession.sharedInstance().setCategory(.record, mode: .measurement, options: .duckOthers)
            try AVAudioSession.sharedInstance().setActive(true, options: .notifyOthersOnDeactivation)
            #endif
            let format = engine.inputNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
            Self.tap(engine.inputNode, format: format, into: request)
            engine.prepare()
            try engine.start()
        } catch {
            engine.inputNode.removeTap(onBus: 0)
            problem = "Das Mikrofon lässt sich gerade nicht benutzen."
            return
        }
        self.request = request
        isListening = true
        task = Self.recognize(recognizer, request) { [weak self] text, isDone in
            guard let self, self.request === request else { return }
            if let text, !text.isEmpty { self.text = text; self.waitForSilence() }
            if isDone { self.stop() }
        }
    }

    func stop() {
        guard isListening else { return }
        isListening = false
        silence?.cancel()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        request = nil
        task = nil
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    /// Stops by itself after a pause; the text stays in the field and is sent by the user.
    private func waitForSilence() {
        silence?.cancel()
        silence = Swift.Task { [weak self] in
            try? await Swift.Task.sleep(for: .seconds(2.5))
            if !Swift.Task.isCancelled { self?.stop() }
        }
    }

    // The system calls these back on its own threads, so they must not belong to the main actor.

    nonisolated private static func askForSpeech() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
    }

    nonisolated private static func tap(_ node: AVAudioInputNode, format: AVAudioFormat, into request: SFSpeechAudioBufferRecognitionRequest) {
        node.removeTap(onBus: 0)
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
    }

    nonisolated private static func recognize(_ recognizer: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest,
                                              update: @escaping @MainActor @Sendable (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            let text = result?.bestTranscription.formattedString
            let isDone = error != nil || result?.isFinal == true
            Swift.Task { @MainActor in update(text, isDone) }
        }
    }
}
