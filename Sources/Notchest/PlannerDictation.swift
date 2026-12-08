import AVFoundation
import Combine
import Speech

/// The planner receives a draft only after a user-initiated dictation session.
@MainActor
final class PlannerDictation: ObservableObject {
    @Published private(set) var isListening = false
    @Published private(set) var message: ServiceText?

    private var session: UUID?
    private var engine: AVAudioEngine?
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var timeout: Task<Void, Never>?
    private var onText: ((String) -> Void)?
    private var transcript = ""
    private var finishing = false

    func start(arabic: Bool, onText: @escaping (String) -> Void) {
        guard !isListening else { return }
        let id = UUID()
        session = id
        self.onText = onText
        isListening = true
        message = nil
        Task { [weak self] in
            guard self?.session == id else { return }
            let locale = Locale(identifier: arabic ? "ar-SA" : "en-US")
            guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.supportsOnDeviceRecognition else {
                self?.fail(id, ServiceText("الإملاء على الجهاز غير متاح لهذه اللغة. يمكنك كتابة المهمة.", "On-device dictation is unavailable for this language. You can type the task."))
                return
            }
            let speechAllowed = await withCheckedContinuation { reply in
                SFSpeechRecognizer.requestAuthorization { reply.resume(returning: $0 == .authorized) }
            }
            guard self?.session == id else { return }
            guard speechAllowed else {
                self?.fail(id, ServiceText("اسمح بالتعرّف على الكلام في إعدادات النظام لاستخدام الإملاء.", "Allow Speech Recognition in System Settings to use dictation."))
                return
            }
            let microphoneAllowed = await AVCaptureDevice.requestAccess(for: .audio)
            guard self?.session == id else { return }
            guard microphoneAllowed else {
                self?.fail(id, ServiceText("اسمح للميكروفون في إعدادات النظام لاستخدام الإملاء.", "Allow microphone access in System Settings to use dictation."))
                return
            }
            self?.listen(id, recognizer: recognizer)
        }
    }

    func stop() {
        guard let id = session, !finishing else { return }
        guard let request else { cancel(); return }
        finishing = true
        stopEngine()
        request.endAudio()
        recognition?.finish()
        timeout?.cancel()
        timeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.complete(id)
        }
    }

    func cancel() {
        session = nil
        timeout?.cancel()
        timeout = nil
        stopEngine()
        request?.endAudio()
        request = nil
        recognition?.cancel()
        recognition = nil
        recognizer = nil
        onText = nil
        transcript = ""
        finishing = false
        isListening = false
    }

    private func listen(_ id: UUID, recognizer: SFSpeechRecognizer) {
        let audioEngine = AVAudioEngine()
        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            fail(id, ServiceText("لا يتوفر مدخل صوت.", "No audio input is available."))
            return
        }
        let audioRequest = SFSpeechAudioBufferRecognitionRequest()
        audioRequest.requiresOnDeviceRecognition = true
        audioRequest.shouldReportPartialResults = true
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in audioRequest.append(buffer) }
        engine = audioEngine
        self.recognizer = recognizer
        request = audioRequest
        recognition = recognizer.recognitionTask(with: audioRequest) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let finished = result?.isFinal == true
            let failed = error != nil
            Task { @MainActor in
                guard let self, self.session == id else { return }
                if let text, !text.isEmpty { self.transcript = text }
                if finished || failed { self.complete(id) }
            }
        }
        do {
            audioEngine.prepare()
            try audioEngine.start()
        } catch {
            fail(id, ServiceText("تعذّر بدء الميكروفون.", "The microphone could not start."))
            return
        }
        timeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    private func stopEngine() {
        guard let engine else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        self.engine = nil
    }

    private func complete(_ id: UUID) {
        guard session == id else { return }
        let value = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let deliver = onText
        cancel()
        if value.isEmpty {
            message = ServiceText("لم يُلتقط نص. جرّب مرة أخرى أو اكتب المهمة.", "No words were captured. Try again or type the task.")
        } else {
            deliver?(value)
        }
    }

    private func fail(_ id: UUID, _ reason: ServiceText) {
        guard session == id else { return }
        cancel()
        message = reason
    }
}
