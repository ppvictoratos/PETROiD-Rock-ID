//
//  BattleResultView.swift
//  PETROiD-Rock-ID
//

import SwiftUI
import UIKit

/// Plays the battle out in four beats: the rocks charge together, they collide with a flash,
/// shake and sparks, the loser cracks and recoils, then the verdict lands. Tapping anywhere
/// skips straight to the finished frame.
struct BattleResultView: View {
    let result: BattleResult
    let onContinue: () -> Void

    private enum Stage: Int, Comparable {
        case idle, clash, impact, verdict, done
        static func < (lhs: Stage, rhs: Stage) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    @State private var stage: Stage = .idle
    @State private var shake: CGFloat = 0
    @State private var flashLevel: Double = 0
    @State private var introTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            Color.rockBackground.ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer()

                Text(result.playerWon ? "YOU WIN" : "YOU LOSE")
                    .font(.system(size: 32, weight: .black, design: .rounded))
                    .italic()
                    .tracking(-1)
                    .foregroundStyle(result.playerWon ? Color.rockPrimary : Color.rockOnSurfaceVariant)
                    .scaleEffect(stage >= .verdict ? 1 : 0.4)
                    .opacity(stage >= .verdict ? 1 : 0)

                battleStage
                    .frame(height: 190)

                HStack(spacing: 20) {
                    battlerCard(name: result.playerName, hardness: result.playerHardnessLabel, won: result.playerWon)
                    Text("VS")
                        .font(.system(size: 14, weight: .black, design: .rounded))
                        .foregroundStyle(Color.rockOnSurfaceVariant)
                    battlerCard(name: result.opponentName, hardness: result.opponentHardnessLabel, won: !result.playerWon)
                }
                .opacity(stage >= .verdict ? 1 : 0)
                .offset(y: stage >= .verdict ? 0 : 20)

                Spacer()

                Button(action: onContinue) {
                    Text("CONTINUE")
                        .font(.system(size: 16, weight: .black, design: .rounded))
                        .tracking(1)
                        .foregroundStyle(Color.rockBackground)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(
                            LinearGradient(
                                colors: [Color.rockPrimaryDim, Color.rockPrimary],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
                .buttonStyle(PressableStyle())
                .opacity(stage == .done ? 1 : 0)
                .allowsHitTesting(stage == .done)
            }
            .padding(32)
            .offset(x: shake)

            Color.white
                .opacity(flashLevel)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onTapGesture { skipIntro() }
        .onAppear { startIntro() }
        .onDisappear { introTask?.cancel() }
    }

    // MARK: - Battle stage

    private var battleStage: some View {
        ZStack {
            // Player's own photo charges in from the left.
            playerPortrait
                .offset(x: xPosition(isPlayer: true))
                .rotationEffect(.degrees(isLoser(isPlayer: true) && stage >= .verdict ? -6 : 0))
                .opacity(isLoser(isPlayer: true) && stage >= .verdict ? 0.45 : 1)
                .overlay {
                    if isLoser(isPlayer: true) {
                        CrackShape()
                            .trim(from: 0, to: stage >= .impact ? 1 : 0)
                            .stroke(Color.rockPrimary, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                            .frame(width: 130, height: 150)
                    }
                }

            // The opponent is a procedurally drawn stone, shaped by its name.
            opponentStone
                .offset(x: xPosition(isPlayer: false))
                .rotationEffect(.degrees(isLoser(isPlayer: false) && stage >= .verdict ? 8 : 0))
                .opacity(isLoser(isPlayer: false) && stage >= .verdict ? 0.45 : 1)

            SparkBurst(isActive: stage >= .impact)
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.72), value: stage)
    }

    private var playerPortrait: some View {
        Group {
            if let uiImage = UIImage(data: result.playerImageData) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.rockSurfaceVariant
            }
        }
        .frame(width: 130, height: 150)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.rockPrimary.opacity(result.playerWon && stage >= .verdict ? 0.9 : 0.25), lineWidth: 2)
        )
        .shadow(color: Color.rockPrimary.opacity(result.playerWon && stage >= .verdict ? 0.6 : 0), radius: 24)
    }

    private var opponentStone: some View {
        JaggedRockShape(seed: Self.seed(for: result.opponentName))
            .fill(
                LinearGradient(
                    colors: [Color.rockSurfaceVariant, Color.rockOutlineVariant],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(
                JaggedRockShape(seed: Self.seed(for: result.opponentName))
                    .stroke(Color.rockOnSurface.opacity(0.25), lineWidth: 1.5)
            )
            .overlay {
                if isLoser(isPlayer: false) {
                    CrackShape()
                        .trim(from: 0, to: stage >= .impact ? 1 : 0)
                        .stroke(Color.rockPrimary, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
            }
            .frame(width: 150, height: 150)
            .shadow(color: Color.rockPrimary.opacity(!result.playerWon && stage >= .verdict ? 0.6 : 0), radius: 24)
    }

    // MARK: - Positions and state

    private func isLoser(isPlayer: Bool) -> Bool {
        isPlayer ? !result.playerWon : result.playerWon
    }

    /// Both rocks start off-screen, meet at the centre, and the loser is pushed back a little on verdict.
    private func xPosition(isPlayer: Bool) -> CGFloat {
        let side: CGFloat = isPlayer ? -1 : 1
        let arrived = stage >= .clash
        let base: CGFloat = arrived ? side * 78 : side * 420
        let recoil: CGFloat = (stage >= .verdict && isLoser(isPlayer: isPlayer)) ? side * 26 : 0
        return base + recoil
    }

    // MARK: - Choreography

    private func startIntro() {
        guard stage == .idle else { return }
        introTask = Task { @MainActor in
            guard await pause(200) else { return }
            stage = .clash

            guard await pause(520) else { return }
            guard await impact() else { return }

            guard await pause(400) else { return }
            stage = .verdict

            guard await pause(450) else { return }
            stage = .done
        }
    }

    /// The collision: haptic and crack sound land on the same frame as the flash, shake and sparks.
    /// Returns false if the intro was cancelled part-way through.
    @MainActor
    private func impact() async -> Bool {
        stage = .impact
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        CrackSoundPlayer.shared.play()

        withAnimation(.easeIn(duration: 0.04)) { flashLevel = 0.85 }
        guard await pause(60) else { return false }
        withAnimation(.easeOut(duration: 0.4)) { flashLevel = 0 }

        let offsets: [CGFloat] = [16, -14, 11, -8, 5, -2, 0]
        for offset in offsets {
            withAnimation(.linear(duration: 0.05)) { shake = offset }
            guard await pause(50) else { return false }
        }
        return true
    }

    private func skipIntro() {
        guard stage != .done else { return }
        introTask?.cancel()
        withAnimation(.none) {
            shake = 0
            flashLevel = 0
            stage = .done
        }
    }

    /// Sleeps for `ms` and reports whether the wait finished without the view's intro being cancelled.
    private func pause(_ ms: Int) async -> Bool {
        do {
            try await Task.sleep(for: .milliseconds(ms))
            return !Task.isCancelled
        } catch {
            return false
        }
    }

    private static func seed(for name: String) -> UInt64 {
        name.unicodeScalars.reduce(UInt64(5381)) { ($0 &* 33) &+ UInt64($1.value) }
    }

    // MARK: - Cards

    private func battlerCard(name: String, hardness: String, won: Bool) -> some View {
        VStack(spacing: 10) {
            Text(name.uppercased())
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .tracking(1)
                .foregroundStyle(Color.rockOnSurface)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(hardness)
                .font(.system(size: 26, weight: .black, design: .rounded))
                .foregroundStyle(won ? Color.rockPrimary : Color.rockOnSurfaceVariant)
        }
        .padding(16)
        .frame(width: 130)
        .background(Color.rockSurfaceVariant.opacity(0.4))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(won ? Color.rockPrimary.opacity(0.6) : Color.clear, lineWidth: 2)
        )
    }
}

// MARK: - Supporting shapes and effects

/// A lumpy polygon whose vertices are jittered by a deterministic generator, so each species
/// always draws the same stone.
private struct JaggedRockShape: Shape {
    let seed: UInt64

    func path(in rect: CGRect) -> Path {
        var state = seed
        func nextUnit() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 11) / Double(1 << 53)
        }

        let vertexCount = 9
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        var path = Path()
        for i in 0..<vertexCount {
            let angle = Double(i) / Double(vertexCount) * 2 * .pi
            let r = radius * CGFloat(0.6 + 0.4 * nextUnit())
            let point = CGPoint(x: center.x + CGFloat(cos(angle)) * r, y: center.y + CGFloat(sin(angle)) * r)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

/// A fixed zigzag fracture that radiates from the middle of a rock.
private struct CrackShape: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let w = rect.width
        let h = rect.height
        var path = Path()
        path.move(to: c)
        path.addLine(to: CGPoint(x: c.x - w * 0.12, y: c.y - h * 0.14))
        path.addLine(to: CGPoint(x: c.x - w * 0.02, y: c.y - h * 0.26))
        path.addLine(to: CGPoint(x: c.x + w * 0.16, y: c.y - h * 0.36))
        path.move(to: CGPoint(x: c.x - w * 0.12, y: c.y - h * 0.14))
        path.addLine(to: CGPoint(x: c.x - w * 0.30, y: c.y - h * 0.02))
        path.move(to: c)
        path.addLine(to: CGPoint(x: c.x + w * 0.10, y: c.y + h * 0.18))
        path.addLine(to: CGPoint(x: c.x + w * 0.28, y: c.y + h * 0.26))
        return path
    }
}

/// Sparks thrown outward from the point of impact. Hidden until `isActive` turns on, then they
/// fly out and fade over 0.6s.
private struct SparkBurst: View {
    let isActive: Bool
    @State private var progress: CGFloat = 0
    private let count = 14

    var body: some View {
        ZStack {
            ForEach(0..<count, id: \.self) { index in
                let angle = Double(index) / Double(count) * 2 * .pi + Double(index % 3) * 0.15
                let distance = (110 + CGFloat(index % 4) * 14) * progress
                Capsule()
                    .fill(index % 2 == 0 ? Color.rockPrimary : Color.white)
                    .frame(width: 14, height: 3)
                    .rotationEffect(.radians(angle))
                    .offset(x: CGFloat(cos(angle)) * distance, y: CGFloat(sin(angle)) * distance)
                    .opacity(isActive ? Double(1 - progress) : 0)
            }
        }
        .onChange(of: isActive) { newValue in
            guard newValue else { return }
            progress = 0
            withAnimation(.easeOut(duration: 0.6)) { progress = 1 }
        }
    }
}
