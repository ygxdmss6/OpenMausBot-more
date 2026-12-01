import AVFAudio
import AVFoundation
import Observation
import Speech
import SwiftUI
import UIKit

/// 原生中文/英文语音听写控制器：零第三方依赖，点一下麦克风说话，实时流式写入聊天输入框。
@Observable
@MainActor
final class SpeechDictationController {
    var isRecording = false
    var errorMessage: String?

    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")) ?? SFSpeechRecognizer()

    func toggle(existingDraft: String, onTextUpdate: @escaping (String) -> Void) {
        if isRecording {
            stop()
        } else {
            Task { await start(existingDraft: existingDraft, onTextUpdate: onTextUpdate) }
        }
    }

    func stop() {
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        audioEngine = nil
        recognitionRequest = nil
        recognitionTask = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func start(existingDraft: String, onTextUpdate: @escaping (String) -> Void) async {
        errorMessage = nil

        let speechStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
        guard speechStatus == .authorized else {
            errorMessage = "请在系统设置中允许 OpenMausBot 使用语音识别"
            return
        }

        let micGranted = await AVAudioApplication.requestRecordPermission()
        guard micGranted else {
            errorMessage = "请在系统设置中允许 OpenMausBot 使用麦克风"
            return
        }

        guard let recognizer, recognizer.isAvailable else {
            errorMessage = "当前设备语音识别暂不可用"
            return
        }

        stop()

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            self.recognitionRequest = request

            let engine = AVAudioEngine()
            let inputNode = engine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
            }

            engine.prepare()
            try engine.start()
            self.audioEngine = engine
            self.isRecording = true
            Haptics.medium()

            let prefix = existingDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            self.recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let result {
                        let spoken = result.bestTranscription.formattedString
                        if !spoken.isEmpty {
                            onTextUpdate(prefix.isEmpty ? spoken : "\(prefix) \(spoken)")
                        }
                        if result.isFinal {
                            self.stop()
                        }
                    }
                    if error != nil && self.isRecording {
                        self.stop()
                    }
                }
            }
        } catch {
            errorMessage = "语音输入启动失败：\(error.localizedDescription)"
            stop()
        }
    }
}

/// 隐藏 SwiftUI 系统导航栏呈现悬浮液态毛玻璃顶栏时，依然 100% 保持 iOS 原生左缘右滑跟手返回手势。
struct InteractivePopGestureEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> EnablerController {
        EnablerController()
    }

    func updateUIViewController(_ uiViewController: EnablerController, context: Context) {}

    final class EnablerController: UIViewController, UIGestureRecognizerDelegate {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            enablePopGesture()
        }

        private func enablePopGesture() {
            guard let nav = navigationController else { return }
            nav.interactivePopGestureRecognizer?.isEnabled = true
            nav.interactivePopGestureRecognizer?.delegate = self
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }
    }
}
