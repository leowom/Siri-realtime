import UIKit

/// Manager for haptic feedback throughout the app.
/// Provides tactile feedback for various user interactions and events.
class HapticManager {
    static let shared = HapticManager()

    // MARK: - Feedback Generators

    private let impactLight = UIImpactFeedbackGenerator(style: .light)
    private let impactMedium = UIImpactFeedbackGenerator(style: .medium)
    private let impactHeavy = UIImpactFeedbackGenerator(style: .heavy)
    private let impactRigid = UIImpactFeedbackGenerator(style: .rigid)
    private let impactSoft = UIImpactFeedbackGenerator(style: .soft)

    private let selectionGenerator = UISelectionFeedbackGenerator()
    private let notificationGenerator = UINotificationFeedbackGenerator()

    // MARK: - Initialization

    private init() {
        prepareGenerators()
    }

    /// Prepares all generators for low-latency feedback.
    /// Call this when the app becomes active.
    func prepareGenerators() {
        impactLight.prepare()
        impactMedium.prepare()
        impactHeavy.prepare()
        impactRigid.prepare()
        impactSoft.prepare()
        selectionGenerator.prepare()
        notificationGenerator.prepare()
    }

    // MARK: - Impact Feedback

    /// Triggers impact feedback with specified style.
    /// - Parameter style: The style of impact feedback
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

    /// Triggers impact feedback with intensity.
    /// - Parameters:
    ///   - style: The style of impact feedback
    ///   - intensity: The intensity (0.0 to 1.0)
    func impact(style: UIImpactFeedbackGenerator.FeedbackStyle = .medium, intensity: CGFloat) {
        switch style {
        case .light:
            impactLight.impactOccurred(intensity: intensity)
        case .medium:
            impactMedium.impactOccurred(intensity: intensity)
        case .heavy:
            impactHeavy.impactOccurred(intensity: intensity)
        case .rigid:
            impactRigid.impactOccurred(intensity: intensity)
        case .soft:
            impactSoft.impactOccurred(intensity: intensity)
        @unknown default:
            impactMedium.impactOccurred(intensity: intensity)
        }
    }

    // MARK: - Selection Feedback

    /// Triggers selection feedback for UI selection changes.
    func selection() {
        selectionGenerator.selectionChanged()
    }

    // MARK: - Notification Feedback

    /// Triggers notification feedback for events.
    /// - Parameter type: The type of notification feedback
    func notification(type: UINotificationFeedbackGenerator.FeedbackType) {
        notificationGenerator.notificationOccurred(type)
    }

    // MARK: - Convenience Methods

    /// Success feedback - use when an action completes successfully.
    func success() {
        notification(type: .success)
    }

    /// Warning feedback - use for non-critical warnings.
    func warning() {
        notification(type: .warning)
    }

    /// Error feedback - use when an action fails.
    func error() {
        notification(type: .error)
    }

    /// Button tap feedback.
    func buttonTap() {
        impact(style: .light)
    }

    /// Toggle switch feedback.
    func toggle() {
        impact(style: .medium)
    }

    /// Start recording feedback.
    func startRecording() {
        impact(style: .medium)
    }

    /// Stop recording feedback.
    func stopRecording() {
        impact(style: .light)
    }

    /// Voice activity detected feedback.
    func voiceActivityDetected() {
        impact(style: .soft, intensity: 0.5)
    }

    /// Response started feedback.
    func responseStarted() {
        impact(style: .soft, intensity: 0.7)
    }

    /// Response completed feedback.
    func responseCompleted() {
        success()
    }

    /// Connection established feedback.
    func connected() {
        success()
    }

    /// Connection lost feedback.
    func disconnected() {
        warning()
    }
}
