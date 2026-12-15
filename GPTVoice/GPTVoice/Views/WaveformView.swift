import SwiftUI

/// Animated waveform visualization for audio activity.
/// Displays different animations based on listening/speaking state.
struct WaveformView: View {
    let isActive: Bool
    let isListening: Bool
    let isSpeaking: Bool

    @State private var phase: Double = 0
    @State private var animationTimer: Timer?

    private let barCount = 40
    private let maxBarHeight: CGFloat = 100

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 3) {
                ForEach(0 ..< barCount, id: \.self) { index in
                    WaveformBar(
                        height: barHeight(for: index, in: geometry.size.width),
                        maxHeight: maxBarHeight,
                        color: barColor,
                        isAnimating: isActive
                    )
                }
            }
            .frame(height: maxBarHeight)
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .onAppear {
            startAnimation()
        }
        .onDisappear {
            stopAnimation()
        }
        .onChange(of: isActive) { _, newValue in
            if newValue {
                startAnimation()
            } else {
                stopAnimation()
            }
        }
    }

    // MARK: - Bar Calculations

    private func barHeight(for index: Int, in _: CGFloat) -> CGFloat {
        guard isActive else { return 5 }

        let normalizedIndex = Double(index) / Double(barCount)
        let frequency = isSpeaking ? 3.0 : 2.0
        let amplitude = isSpeaking ? 0.8 : (isListening ? 0.6 : 0.3)

        // Create wave pattern
        let wave1 = sin((normalizedIndex * .pi * frequency) + phase)
        let wave2 = sin((normalizedIndex * .pi * frequency * 1.5) + phase * 0.8)
        let wave3 = sin((normalizedIndex * .pi * frequency * 2.0) + phase * 1.2)

        let combinedWave = (wave1 + wave2 * 0.5 + wave3 * 0.25) / 1.75

        let baseHeight: CGFloat = 10
        let waveHeight = combinedWave * amplitude * Double(maxBarHeight - baseHeight)

        return max(baseHeight, baseHeight + CGFloat(waveHeight))
    }

    private var barColor: Color {
        if isSpeaking {
            .purple
        } else if isListening {
            .green
        } else {
            .white.opacity(0.5)
        }
    }

    // MARK: - Animation

    private func startAnimation() {
        animationTimer?.invalidate()
        animationTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
            withAnimation(.linear(duration: 0.05)) {
                phase += 0.15
                if phase > .pi * 2 {
                    phase -= .pi * 2
                }
            }
        }
    }

    private func stopAnimation() {
        animationTimer?.invalidate()
        animationTimer = nil
        phase = 0
    }
}

/// Individual bar in the waveform visualization.
struct WaveformBar: View {
    let height: CGFloat
    let maxHeight: CGFloat
    let color: Color
    let isAnimating: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(
                LinearGradient(
                    colors: [color, color.opacity(0.6)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 4, height: height)
            .animation(
                isAnimating ? .easeInOut(duration: 0.1) : .default,
                value: height
            )
    }
}

#Preview {
    ZStack {
        Color.black.ignoresSafeArea()

        WaveformView(isActive: true, isListening: true, isSpeaking: false)
            .frame(height: 150)
    }
}
