//
//  ContentView.swift
//  PETROiD-Rock-ID
//

import ComposableArchitecture
import SwiftUI
import UIKit

struct ContentView: View {
    @Bindable var store: StoreOf<RockBattleFeature>

    var body: some View {
        ZStack {
            Color.rockBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                header
                Spacer()
                VStack(spacing: 48) {
                    rosterGrid
                    battleButton
                }
                Spacer()
                footer
            }
            .padding(32)

            if store.isIdentifying {
                identifyingOverlay
            }
        }
        .onAppear { store.send(.onAppear) }
        .fullScreenCover(
            isPresented: Binding(
                get: { store.isShowingCamera },
                set: { store.send(.cameraPresented($0)) }
            )
        ) {
            CameraCaptureView(
                onCapture: { image in
                    let imageData = image.jpegData(compressionQuality: RockBattleFeature.imageCompressionQuality) ?? Data()
                    store.send(.photoCaptured(imageData))
                },
                onCancel: { store.send(.cameraPresented(false)) }
            )
            .ignoresSafeArea()
        }
        .sheet(item: $store.scope(state: \.contribution, action: \.contribution)) { contributionStore in
            ContributionView(store: contributionStore, onClose: { store.send(.contribution(.dismiss)) })
        }
        .alert(
            "That doesn't look like a rock",
            isPresented: Binding(
                get: { store.isShowingNotARockAlert },
                set: { if !$0 { store.send(.notARockAlertDismissed) } }
            )
        ) {
            Button("OK", role: .cancel) {}
            Button("It is a rock") { store.send(.overrideRejectedAsRock) }
        } message: {
            Text("Try another photo with the rock in clear view, or tell PETROiD it is a rock.")
        }
        .confirmationDialog(
            "What kind of rock is it?",
            isPresented: Binding(
                get: { store.isPickingOverrideSpecies },
                set: { if !$0 { store.send(.overrideCancelled) } }
            ),
            titleVisibility: .visible
        ) {
            ForEach(ContributionFeature.labelChoices, id: \.self) { name in
                Button(name) { store.send(.overrideSpeciesChosen(name)) }
            }
            Button("Cancel", role: .cancel) { store.send(.overrideCancelled) }
        } message: {
            Text("It joins your roster. To help train the model, add it from the contribution screen.")
        }
        .confirmationDialog(
            "Delete this rock?",
            isPresented: Binding(
                get: { store.rockPendingDeletion != nil },
                set: { if !$0 { store.send(.deleteCancelled) } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { store.send(.deleteConfirmed) }
            Button("Cancel", role: .cancel) { store.send(.deleteCancelled) }
        } message: {
            Text("It will be removed from your roster along with its photo and wins.")
        }
        .sheet(
            item: Binding(
                get: { store.battleResult },
                set: { if $0 == nil { store.send(.battleResultDismissed) } }
            )
        ) { result in
            BattleResultView(result: result, onContinue: { store.send(.battleResultDismissed) })
        }
    }

    // MARK: - Sections

    private var header: some View {
        Text("PETROiD")
            .font(.system(size: 34, weight: .black, design: .rounded))
            .italic()
            .tracking(-1)
            .foregroundStyle(Color.rockPrimary)
            .padding(.top, 8)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .trailing) {
                Button { store.send(.contributeTapped) } label: {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Color.rockOnSurfaceVariant)
                }
                .accessibilityLabel("Contribute to the training set")
            }
    }

    private var rosterGrid: some View {
        HStack(spacing: 12) {
            ForEach(0..<RockBattleFeature.maxRocks, id: \.self) { index in
                RockSlotView(
                    state: slotState(at: index),
                    isStaged: isStaged(at: index),
                    action: { store.send(.slotTapped(index)) },
                    onDelete: deleteAction(at: index)
                )
            }
        }
    }

    private var isBattleEnabled: Bool {
        store.stagedRock != nil && store.isOpponentNearby && !store.isBattling
    }

    private var battleButton: some View {
        Button(action: { store.send(.battleButtonTapped) }) {
            HStack(spacing: 12) {
                Image(systemName: "figure.fencing")
                    .font(.system(size: 22, weight: .bold))
                Text("BATTLE")
                    .font(.system(size: 20, weight: .black, design: .rounded))
                    .tracking(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 22)
            .foregroundStyle(store.isOpponentNearby ? (store.stagedRock == nil ? Color.rockOnSurfaceVariant.opacity(0.5) : Color.rockBackground) : Color.rockOnSurfaceVariant.opacity(0.5))
            .background(battleButtonBackground)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay {
                // Dashed outline marks "no opponent in range" — distinct from the plain grey "nothing staged" state.
                if !store.isOpponentNearby {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(Color.rockOutlineVariant, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                }
            }
            .shadow(color: Color.rockPrimary.opacity(isBattleEnabled ? 0.25 : 0), radius: 30)
        }
        .buttonStyle(PressableStyle())
        .disabled(!isBattleEnabled)
        .accessibilityHint(store.isOpponentNearby ? "" : "No opponent nearby")
    }

    @ViewBuilder
    private var battleButtonBackground: some View {
        if !store.isOpponentNearby || store.stagedRock == nil {
            Color.rockSurfaceVariant
        } else {
            LinearGradient(colors: [Color.rockPrimaryDim, Color.rockPrimary], startPoint: .leading, endPoint: .trailing)
        }
    }

    private var footer: some View {
        HStack {
            HStack(spacing: 8) {
                Text("WINS")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(1.5)
                    .foregroundStyle(Color.rockOnSurfaceVariant)
                Text(store.stagedRock.map { "\($0.wins)" } ?? "—")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.rockPrimary)
            }
            Spacer()
            Rectangle()
                .fill(Color.rockOutlineVariant.opacity(0.3))
                .frame(width: 1, height: 12)
            Spacer()
            HStack(spacing: 8) {
                Text("HARDNESS")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(1.5)
                    .foregroundStyle(Color.rockOnSurfaceVariant)
                Text(store.stagedRock?.hardnessLabel ?? "—")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.rockOnSurface)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.rockSurface.opacity(0.4))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.05), lineWidth: 1)
        )
    }

    private var identifyingOverlay: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 16) {
                if let pendingImageData = store.pendingImageData, let uiImage = UIImage(data: pendingImageData) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 140, height: 140)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .clipped()
                }
                ProgressView()
                    .tint(Color.rockPrimary)
                Text("IDENTIFYING…")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .tracking(2)
                    .foregroundStyle(Color.rockPrimary)
            }
            .padding(24)
            .background(Color.rockSurface)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    // MARK: - Slot logic

    private func slotState(at index: Int) -> RockSlotState {
        if index < store.rocks.count {
            return .filled(store.rocks[index])
        } else if index == store.rocks.count {
            return .activeEmpty
        } else {
            return .locked
        }
    }

    private func deleteAction(at index: Int) -> (() -> Void)? {
        guard index < store.rocks.count else { return nil }
        let id = store.rocks[index].id
        return { store.send(.deleteRequested(id)) }
    }

    private func isStaged(at index: Int) -> Bool {
        index < store.rocks.count && store.rocks[index].id == store.stagedRockID
    }
}

#Preview {
    ContentView(
        store: Store(initialState: RockBattleFeature.State()) {
            RockBattleFeature()
        }
    )
}
