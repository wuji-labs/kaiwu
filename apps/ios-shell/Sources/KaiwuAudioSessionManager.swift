// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import AVFoundation
import Foundation

/// 管理全局 AVAudioSession 在 idle / ptt / voiceCall / playback 四态切换，并派发音频中断与路由变更事件。
final class KaiwuAudioSessionManager {
    static let shared = KaiwuAudioSessionManager()

    enum Mode: String {
        case idle
        case ptt
        case voiceCall
        case playback
    }

    var onEvent: ((_ type: String, _ payload: [String: Any]) -> Void)?

    private let queue = DispatchQueue(label: "com.wujilabs.kaiwu.audioSession")
    private var currentMode: Mode = .idle
    private var isObserving = false

    private init() {
        startObservingNotifications()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func startObservingNotifications() {
        guard !isObserving else { return }
        isObserving = true
        let nc = NotificationCenter.default
        nc.addObserver(
            self,
            selector: #selector(handleAudioInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance()
        )
        nc.addObserver(
            self,
            selector: #selector(handleRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance()
        )
    }

    /// 配置音频会话模式并返回当前硬件音频路由快照。
    func configure(
        mode: Mode,
        preferSpeaker: Bool = true,
        allowBluetooth: Bool = true,
        completion: @escaping (Result<[String: Any], Error>) -> Void
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            let session = AVAudioSession.sharedInstance()
            do {
                switch mode {
                case .idle:
                    try session.setActive(false, options: [.notifyOthersOnDeactivation])

                case .ptt:
                    var options: AVAudioSession.CategoryOptions = []
                    if allowBluetooth {
                        options.insert(.allowBluetooth)
                        options.insert(.allowBluetoothA2DP)
                    }
                    if preferSpeaker {
                        options.insert(.defaultToSpeaker)
                    }
                    try session.setCategory(.playAndRecord, mode: .voiceChat, options: options)
                    try session.setActive(true, options: [])

                case .voiceCall:
                    var options: AVAudioSession.CategoryOptions = []
                    if allowBluetooth {
                        options.insert(.allowBluetooth)
                        options.insert(.allowBluetoothA2DP)
                    }
                    if preferSpeaker {
                        options.insert(.defaultToSpeaker)
                    }
                    try session.setCategory(.playAndRecord, mode: .voiceChat, options: options)
                    try session.setActive(true, options: [])

                case .playback:
                    // .playback 类别仅允许兼容的播放选项（系统会自动路由至已连接的蓝牙 A2DP 设备）。
                    let options: AVAudioSession.CategoryOptions = [.allowAirPlay]
                    try session.setCategory(.playback, mode: .spokenAudio, options: options)
                    try session.setActive(true, options: [])
                }

                self.currentMode = mode
                let snapshot = self.buildStatePayload(session: session, mode: mode)
                DispatchQueue.main.async {
                    completion(.success(snapshot))
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
            }
        }
    }

    private func buildStatePayload(session: AVAudioSession, mode: Mode) -> [String: Any] {
        let outputs: [[String: Any]] = session.currentRoute.outputs.map { port in
            [
                "portType": port.portType.rawValue,
                "portName": port.portName,
            ]
        }
        let inputs: [[String: Any]] = session.currentRoute.inputs.map { port in
            [
                "portType": port.portType.rawValue,
                "portName": port.portName,
            ]
        }
        return [
            "mode": mode.rawValue,
            "category": session.category.rawValue,
            "sessionMode": session.mode.rawValue,
            "sampleRate": session.sampleRate,
            "inputAvailable": session.isInputAvailable,
            "outputs": outputs,
            "inputs": inputs,
        ]
    }

    // MARK: - Notifications

    @objc private func handleAudioInterruption(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let typeRaw = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else {
            return
        }

        let phase: String
        var shouldResume = false
        switch type {
        case .began:
            phase = "began"
        case .ended:
            phase = "ended"
            if let optionsRaw = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt {
                let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
                shouldResume = options.contains(.shouldResume)
            }
        @unknown default:
            phase = "unknown"
        }

        var reasonString = "default"
        if let reasonRaw = userInfo[AVAudioSessionInterruptionReasonKey] as? UInt,
           let reason = AVAudioSession.InterruptionReason(rawValue: reasonRaw) {
            reasonString = Self.interruptionReasonName(reason)
        }

        let modeValue = queue.sync { currentMode.rawValue }
        let payload: [String: Any] = [
            "kind": "interruption",
            "phase": phase,
            "shouldResume": shouldResume,
            "reason": reasonString,
            "mode": modeValue,
        ]
        DispatchQueue.main.async { [weak self] in
            self?.onEvent?("audio.interruption", payload)
        }
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let reasonRaw = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else {
            return
        }

        let session = AVAudioSession.sharedInstance()
        let outputs: [[String: Any]] = session.currentRoute.outputs.map { port in
            [
                "portType": port.portType.rawValue,
                "portName": port.portName,
            ]
        }
        let inputs: [[String: Any]] = session.currentRoute.inputs.map { port in
            [
                "portType": port.portType.rawValue,
                "portName": port.portName,
            ]
        }
        let modeValue = queue.sync { currentMode.rawValue }
        let shouldPause = (reason == .oldDeviceUnavailable)
        let payload: [String: Any] = [
            "kind": "routeChange",
            "phase": "routeChanged",
            "routeReason": Self.routeChangeReasonName(reason),
            "shouldPause": shouldPause,
            "mode": modeValue,
            "outputs": outputs,
            "inputs": inputs,
        ]
        DispatchQueue.main.async { [weak self] in
            self?.onEvent?("audio.interruption", payload)
        }
    }

    private static func interruptionReasonName(_ reason: AVAudioSession.InterruptionReason) -> String {
        switch reason {
        case .default: return "default"
        case .appWasSuspended: return "appWasSuspended"
        case .builtInMicMuted: return "builtInMicMuted"
        default:
            if #available(iOS 17.0, *), reason == .routeDisconnected {
                return "routeDisconnected"
            }
            return "unknown"
        }
    }

    private static func routeChangeReasonName(_ reason: AVAudioSession.RouteChangeReason) -> String {
        switch reason {
        case .unknown: return "unknown"
        case .newDeviceAvailable: return "newDeviceAvailable"
        case .oldDeviceUnavailable: return "oldDeviceUnavailable"
        case .categoryChange: return "categoryChange"
        case .override: return "override"
        case .wakeFromSleep: return "wakeFromSleep"
        case .noSuitableRouteForCategory: return "noSuitableRouteForCategory"
        case .routeConfigurationChange: return "routeConfigurationChange"
        @unknown default: return "unknown"
        }
    }
}
