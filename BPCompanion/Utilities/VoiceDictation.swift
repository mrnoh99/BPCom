import Foundation
import Speech
import AVFoundation

/// Live speech-to-text for the meal Food field. Uses Apple's speech recognition in the
/// language chosen under Settings › AI Food Recognition › Answer language.
@MainActor
final class VoiceDictation: ObservableObject {
    @Published private(set) var transcript = ""
    @Published private(set) var isListening = false
    @Published var error: String?

    private var recognizer: SFSpeechRecognizer?
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    private static func locale(for language: ScanResultLanguage) -> Locale {
        switch language {
        case .korean: return Locale(identifier: "ko-KR")
        case .english: return Locale(identifier: "en-US")
        case .japanese: return Locale(identifier: "ja-JP")
        case .chinese: return Locale(identifier: "zh-CN")
        }
    }

    func toggle() {
        if isListening { stop() } else { Task { await start() } }
    }

    func start() async {
        error = nil
        transcript = ""
        guard await requestPermissions() else {
            error = "Allow Speech Recognition and Microphone for BP Companion in Settings."
            return
        }
        let recognizer = SFSpeechRecognizer(locale: Self.locale(for: ScanResultLanguage.current()))
        guard let recognizer, recognizer.isAvailable else {
            error = "Speech recognition is not available right now."
            return
        }
        self.recognizer = recognizer
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            self.request = request

            let input = engine.inputNode
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
                request.append(buffer)
            }
            engine.prepare()
            try engine.start()
            isListening = true

            task = recognizer.recognitionTask(with: request) { [weak self] result, err in
                let text = result?.bestTranscription.formattedString
                let finished = (result?.isFinal ?? false) || err != nil
                Task { @MainActor in
                    guard let self else { return }
                    if let text { self.transcript = text }
                    if finished { self.stop() }
                }
            }
        } catch {
            self.error = "Could not start listening: \(error.localizedDescription)"
            stop()
        }
    }

    func stop() {
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        isListening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func requestPermissions() async -> Bool {
        let speech: Bool = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await withCheckedContinuation { cont in
            AVAudioApplication.requestRecordPermission { cont.resume(returning: $0) }
        }
    }
}
