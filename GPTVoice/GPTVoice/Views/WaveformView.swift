import SwiftUI

/// Animated waveform visualization for audio activity.
/// Displays different animations based on listening/speaking state.
struct WaveformView: View {
    let isActive: Bool
    let isListening: Bool
    let isSpeaking: Bool
    let audioLevel: Float

    @State private var phase: Double = 0
    @State private var animationTimer: Timer?

    private let barCount = 40
    private let maxBarHeight: CGFloat = 100

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 3) {
                ForEach(0..<barCount, id: \.self) { index in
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

    private func barHeight(for index: Int, in width: CGFloat) -> CGFloat {
        guard isActive else { return 5 }

        let normalizedIndex = Double(index) / Double(barCount)
        let frequency = isSpeaking ? 3.0 : 2.0
        let amplitude = isSpeaking ? 0.8 : (isListening ? 0.6 : 0.3)

        // Create wave pattern
        let wave1 = sin((normalizedIndex * .pi * frequency) + phase)
        let wave2 = sin((normalizedIndex * .pi * frequency * 1.5) + phase * 0.8)
        let wave3 = sin((normalizedIndex * .pi * frequency * 2.0) + phase * 1.2)

        let combinedWave = (wave1 + wave2 * 0.5 + wave3 * 0.25) / 1.75

        // Add audio level influence
        let audioInfluence = Double(audioLevel) * 0.5

        // Calculate height
        let baseHeight: CGFloat = 10
        let waveHeight = (combinedWave * amplitude + audioInfluence) * Double(maxBarHeight - baseHeight)

        return max(baseHeight, baseHeight + CGFloat(waveHeight))
    }

    private var barColor: Color {
        if isSpeaking {
            return .purple
        } else if isListening {
            return .green
        } else {
            return .white.opacity(0.5)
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

/// Alternative circular waveform visualization.
struct CircularWaveformView: View {
    let isActive: Bool
    let isListening: Bool
    let isSpeaking: Bool
    let audioLevel: Float

    @State private var scale: CGFloat = 1.0
    @State private var rotation: Double = 0

    private let ringCount = 3

    var body: some View {
        ZStack {
            ForEach(0..<ringCount, id: \.self) { index in
                Circle()
                    .stroke(
                        ringColor.opacity(ringOpacity(for: index)),
                        lineWidth: 2
                    )
                    .frame(width: ringSize(for: index), height: ringSize(for: index))
                    .scaleEffect(scale + CGFloat(index) * 0.1)
                    .rotationEffect(.degrees(rotation + Double(index) * 30))
            }

            // Center circle
            Circle()
                .fill(centerColor)
                .frame(width: 60, height: 60)
                .scaleEffect(1.0 + CGFloat(audioLevel) * 0.3)
                .animation(.easeInOut(duration: 0.1), value: audioLevel)

            // Microphone icon
            Image(systemName: isListening ? "waveform" : "mic.fill")
                .font(.title)
                .foregroundColor(.white)
        }
        .onAppear {
            if isActive {
                startAnimations()
            }
        }
        .onChange(of: isActive) { _, newValue in
            if newValue {
                startAnimations()
            } else {
                stopAnimations()
            }
        }
    }

    private var ringColor: Color {
        if isSpeaking {
            return .purple
        } else if isListening {
            return .green
        } else {
            return .gray
        }
    }

    private var centerColor: Color {
        if isSpeaking {
            return .purple.opacity(0.8)
        } else if isListening {
            return .green.opacity(0.8)
        } else if isActive {
            return .blue.opacity(0.8)
        } else {
            return .gray.opacity(0.5)
        }
    }

    private func ringSize(for index: Int) -> CGFloat {
        80 + CGFloat(index) * 40
    }

    private func ringOpacity(for index: Int) -> Double {
        guard isActive else { return 0.2 }
        return 0.6 - Double(index) * 0.15
    }

    private func startAnimations() {
        withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
            scale = 1.1
        }
        withAnimation(.linear(duration: 10).repeatForever(autoreverses: false)) {
            rotation = 360
        }
    }

    private func stopAnimations() {
        withAnimation(.easeOut(duration: 0.3)) {
            scale = 1.0
            rotation = 0
        }
    }
}

/// Pulsing dot visualization for minimal UI.
struct PulsingDotView: View {
    let isActive: Bool
    let isListening: Bool
    let isSpeaking: Bool

    @State private var isPulsing = false

    var body: some View {
        ZStack {
            // Outer pulse
            Circle()
                .fill(dotColor.opacity(0.3))
                .frame(width: 80, height: 80)
                .scaleEffect(isPulsing ? 1.5 : 1.0)
                .opacity(isPulsing ? 0 : 0.5)

            // Middle pulse
            Circle()
                .fill(dotColor.opacity(0.5))
                .frame(width: 60, height: 60)
                .scaleEffect(isPulsing ? 1.3 : 1.0)
                .opacity(isPulsing ? 0.2 : 0.7)

            // Inner dot
            Circle()
                .fill(dotColor)
                .frame(width: 40, height: 40)
        }
        .animation(
            isActive ? .easeInOut(duration: 1.0).repeatForever(autoreverses: true) : .default,
            value: isPulsing
        )
        .onChange(of: isActive) { _, newValue in
            isPulsing = newValue
        }
        .onAppear {
            isPulsing = isActive
        }
    }

    private var dotColor: Color {
        if isSpeaking {
            return .purple
        } else if isListening {
            return .green
        } else if isActive {
            return .blue
        } else {
            return .gray
        }
    }
}

#Preview {
    ZStack {
        Color.black.ignoresSafeArea()

        VStack(spacing: 50) {
            WaveformView(
                isActive: true,
                isListening: true,
                isSpeaking: false,
                audioLevel: 0.5
            )
            .frame(height: 150)

            CircularWaveformView(
                isActive: true,
                isListening: false,
                isSpeaking: true,
                audioLevel: 0.3
            )
            .frame(height: 200)

            PulsingDotView(
                isActive: true,
                isListening: true,
                isSpeaking: false
            )
        }
    }
}
