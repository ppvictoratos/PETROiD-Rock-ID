//
//  ContributionView.swift
//  PETROiD-Rock-ID
//

import ComposableArchitecture
import SwiftUI
import UIKit

struct ContributionView: View {
    @Bindable var store: StoreOf<ContributionFeature>
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.rockBackground.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    if store.candidates.isEmpty {
                        emptyState
                    } else {
                        rockPicker
                        if store.selectedRock != nil { submitForm }
                    }
                    if !store.contributions.isEmpty { submissions }
                }
                .padding(24)
            }
        }
        .onAppear { store.send(.onAppear) }
        .alert("Couldn't build the export", isPresented: Binding(
            get: { store.didExportFail },
            set: { if !$0 { store.send(.exportErrorDismissed) } }
        )) {
            Button("OK", role: .cancel) {}
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                Text("TRAIN PETROiD")
                    .font(.system(size: 24, weight: .black, design: .rounded))
                    .italic()
                    .foregroundStyle(Color.rockPrimary)
                Text("Know a rock? Label it and offer it to the training set. Geologists review every submission before it's used.")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.rockOnSurfaceVariant)
            }
            Spacer()
            Button("Done", action: onClose)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(Color.rockPrimary)
        }
    }

    private var emptyState: some View {
        Text("Identify a rock first, then come back to contribute it.")
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.rockOnSurfaceVariant)
            .frame(maxWidth: .infinity)
            .padding(32)
            .background(Color.rockSurface)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var rockPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("YOUR ROCKS")
            HStack(spacing: 12) {
                ForEach(store.candidates) { rock in
                    let submitted = store.submittedRockIDs.contains(rock.id)
                    Button { store.send(.rockSelected(rock.id)) } label: {
                        thumbnail(rock)
                            .opacity(submitted ? 0.4 : 1)
                            .overlay(alignment: .topTrailing) {
                                if submitted {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.rockPrimary)
                                        .padding(6)
                                }
                            }
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(store.selectedRockID == rock.id ? Color.rockPrimary : .clear, lineWidth: 3)
                            )
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(submitted)
                    .accessibilityLabel("\(rock.name)\(submitted ? ", already submitted" : "")")
                }
            }
        }
    }

    private func thumbnail(_ rock: RockRecord) -> some View {
        Group {
            if let image = UIImage(data: rock.imageData) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Color.rockSurfaceVariant
            }
        }
        .frame(width: 96, height: 96)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var submitForm: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionTitle("WHAT IS IT?")
            Picker("Rock type", selection: Binding(
                get: { store.labelName ?? "" },
                set: { store.send(.labelSelected($0)) }
            )) {
                ForEach(ContributionFeature.labelChoices, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.menu)
            .tint(Color.rockPrimary)

            Toggle(isOn: Binding(
                get: { store.hasConsented },
                set: { store.send(.consentToggled($0)) }
            )) {
                Text("I identified this rock myself and agree to share this photo and label for review. It only leaves this device if I export and send it.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.rockOnSurfaceVariant)
            }
            .tint(Color.rockPrimary)

            Button { store.send(.submitTapped) } label: {
                Text("SUBMIT FOR REVIEW")
                    .font(.system(size: 15, weight: .black, design: .rounded))
                    .tracking(1)
                    .foregroundStyle(store.canSubmit ? Color.rockBackground : Color.rockOnSurfaceVariant.opacity(0.5))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(store.canSubmit ? Color.rockPrimary : Color.rockSurfaceVariant)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(PressableStyle())
            .disabled(!store.canSubmit)
        }
        .padding(16)
        .background(Color.rockSurface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var submissions: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("MY SUBMISSIONS")
            ForEach(store.contributions) { c in
                HStack {
                    Text(c.labelName)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.rockOnSurface)
                    Spacer()
                    Text(c.status.rawValue.uppercased())
                        .font(.system(size: 10, weight: .black, design: .rounded))
                        .tracking(1)
                        .foregroundStyle(c.status == .approved ? Color.rockPrimary : Color.rockOnSurfaceVariant)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Color.rockSurface)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if let url = store.exportURL {
                ShareLink(item: url) {
                    Label("Share export for review", systemImage: "square.and.arrow.up")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.rockPrimary)
                }
            } else {
                Button { store.send(.exportTapped) } label: {
                    HStack {
                        if store.isExporting { ProgressView().tint(Color.rockPrimary) }
                        Text("Prepare export")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.rockPrimary)
                    }
                }
                .disabled(store.isExporting)
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .tracking(1.5)
            .foregroundStyle(Color.rockOnSurfaceVariant)
    }
}
