import AVFoundation
import Foundation
import NaviCoreStub

public enum UwpManeuverGuide {
    public static func phraseVi(for maneuverId: UInt8) -> String {
        switch maneuverId {
        case 1: return "Đi thẳng"
        case 2: return "Chếch trái"
        case 3: return "Rẽ trái"
        case 4: return "Rẽ ngoặt trái"
        case 5: return "Chếch phải"
        case 6: return "Rẽ phải"
        case 7: return "Rẽ ngoặt phải"
        case 8: return "Quay đầu trái"
        case 9: return "Quay đầu phải"
        case 10: return "Vào vòng xuyến"
        case 11: return "Giữ làn trái"
        case 12: return "Giữ làn phải"
        case 13: return "Nhập làn"
        case 14: return "Sắp đến điểm đến"
        case 15: return "Đi bộ đoạn cuối"
        default: return "Tiếp tục di chuyển"
        }
    }

    public static func sfSymbol(for maneuverId: UInt8) -> String {
        switch maneuverId {
        case 1: return "arrow.up"
        case 2, 11: return "arrow.up.left"
        case 3: return "arrow.turn.up.left"
        case 4: return "arrow.turn.down.left"
        case 5, 12: return "arrow.up.right"
        case 6: return "arrow.turn.up.right"
        case 7: return "arrow.turn.down.right"
        case 8: return "arrow.uturn.left"
        case 9: return "arrow.uturn.right"
        case 10: return "arrow.triangle.2.circlepath"
        case 13: return "arrow.merge"
        case 14: return "mappin.and.ellipse"
        case 15: return "figure.walk"
        default: return "location.north.fill"
        }
    }

    public static func cameraPhraseVi(camType: UInt8, camDistM: UInt16, speedLimitKph: UInt8) -> String? {
        guard camType > 0, camDistM > 0, camDistM <= 400 else { return nil }
        let label: String
        switch camType {
        case 1: label = "camera tốc độ"
        case 2: label = "camera đèn đỏ"
        case 3: label = "camera sai làn hoặc cấm rẽ"
        case 4: label = "khu vực kiểm tra giao thông"
        default: return nil
        }
        if speedLimitKph > 0 && camType != 4 {
            return "Phía trước \(camDistM) mét có \(label), giới hạn \(speedLimitKph) ki lô mét giờ"
        }
        return "Phía trước \(camDistM) mét có \(label)"
    }
}

public protocol SpeechSynthesizing: AnyObject {
    func speak(text: String, language: String)
    func stopSpeaking()
}

public final class NativeAVSpeechSynthesizer: NSObject, SpeechSynthesizing, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()

    public override init() {
        super.init()
        synthesizer.delegate = self
    }

    public func speak(text: String, language: String) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(utterance)
    }

    public func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

@MainActor
public final class VietnameseVoiceNavigator {
    public static let localeCode = "vi-VN"

    private let synthesizer: SpeechSynthesizing
    private let minCooldownSeconds: TimeInterval
    private let now: () -> Date
    private var lastKey: String?
    private var lastSpokenAt: Date?

    public init(
        synthesizer: SpeechSynthesizing = NativeAVSpeechSynthesizer(),
        minCooldownSeconds: TimeInterval = 12.0,
        now: @escaping () -> Date = Date.init
    ) {
        self.synthesizer = synthesizer
        self.minCooldownSeconds = max(1.0, minCooldownSeconds)
        self.now = now
    }

    public func announceIfNeeded(snapshot: TripSnapshot) {
        guard snapshot.state == .navigating else { return }
        let bucket = (snapshot.maneuverDistM / 50) * 50
        let key = "\(snapshot.maneuverId)|\(bucket)|\(snapshot.streetName)|\(snapshot.camType)"
        let current = now()
        if let lastSpokenAt, current.timeIntervalSince(lastSpokenAt) < minCooldownSeconds { return }
        if key == lastKey, let lastSpokenAt, current.timeIntervalSince(lastSpokenAt) < minCooldownSeconds * 2 { return }

        let prompt = formatAnnouncement(snapshot: snapshot)
        guard !prompt.isEmpty else { return }
        lastKey = key
        lastSpokenAt = current
        synthesizer.speak(text: prompt, language: Self.localeCode)
    }

    public func stop() {
        lastKey = nil
        lastSpokenAt = nil
        synthesizer.stopSpeaking()
    }

    public func formatAnnouncement(snapshot: TripSnapshot) -> String {
        let action = UwpManeuverGuide.phraseVi(for: snapshot.maneuverId)
        let street = snapshot.streetName.trimmingCharacters(in: .whitespacesAndNewlines)
        let navLine = street.isEmpty
            ? "\(action) sau \(snapshot.maneuverDistM) mét"
            : "\(action) sau \(snapshot.maneuverDistM) mét vào \(street)"
        if let camLine = UwpManeuverGuide.cameraPhraseVi(
            camType: snapshot.camType, camDistM: snapshot.camDistM, speedLimitKph: snapshot.speedLimitKph
        ) {
            return "\(navLine). \(camLine)"
        }
        return navLine
    }
}
