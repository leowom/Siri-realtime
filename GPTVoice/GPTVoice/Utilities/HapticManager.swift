import UIKit

/// Plays haptic feedback for the assistant's events. Call it on the main thread.
class HapticManager {
    static let shared = HapticManager()

    private let impactLight = UIImpactFeedbackGenerator(style: .light)
    private let impactMedium = UIImpactFeedbackGenerator(style: .medium)
    private let impactHeavy = UIImpactFeedbackGenerator(style: .heavy)
    private let impactRigid = UIImpactFeedbackGenerator(style: .rigid)
    private let impactSoft = UIImpactFeedbackGenerator(style: .soft)
    private let notificationGenerator = UINotificationFeedbackGenerator()

    private init() {
        // Prepared generators respond with less latency.
        [impactLight, impactMedium, impactHeavy, impactRigid, impactSoft].forEach { $0.prepare() }
        notificationGenerator.prepare()
    }

    func impact(style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        switch style {
        case .light:
            impactLight.impactOccurred()
        case .medium:
            impactMedium.impactOccurred()
        case .heavy:
            impactHeavy.impactOccurred()
        case .rigid:
            impactRigid.impactOccurred()
        case .soft:
            impactSoft.impactOccurred()
        @unknown default:
            impactMedium.impactOccurred()
        }
    }

    func notification(type: UINotificationFeedbackGenerator.FeedbackType) {
        notificationGenerator.notificationOccurred(type)
    }
}
