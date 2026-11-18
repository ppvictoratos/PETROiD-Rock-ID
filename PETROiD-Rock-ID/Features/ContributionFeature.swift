//
//  ContributionFeature.swift
//  PETROiD-Rock-ID
//

import ComposableArchitecture
import Foundation

/// "Add to the training set": pick one of your rocks, confirm or correct its type, consent, and queue it
/// for review. Submissions are stored on-device as `pending`; export builds a zip to send to reviewers.
@Reducer
struct ContributionFeature {
    static let labelChoices: [String] = RockSpecies.catalog.map(\.name).sorted()

    /// Only real catalog rocks can be contributed — easter eggs like "Homosapien" never belong in training data.
    static func isContributable(_ rock: RockRecord) -> Bool {
        labelChoices.contains(rock.name)
    }

    @ObservableState
    struct State: Equatable {
        var candidates: IdentifiedArrayOf<RockRecord> = []
        var contributions: IdentifiedArrayOf<Contribution> = []
        var selectedRockID: RockRecord.ID?
        var labelName: String?
        var hasConsented = false
        var isExporting = false
        var exportURL: URL?
        var didExportFail = false

        var selectedRock: RockRecord? {
            selectedRockID.flatMap { candidates[id: $0] }
        }

        var submittedRockIDs: Set<RockRecord.ID> {
            Set(contributions.map(\.rockID))
        }

        func isSubmitted(_ rockID: RockRecord.ID) -> Bool {
            submittedRockIDs.contains(rockID)
        }

        var canSubmit: Bool {
            guard let rockID = selectedRockID, labelName != nil else { return false }
            return hasConsented && !isSubmitted(rockID)
        }
    }

    enum Action: Equatable, Sendable {
        case onAppear
        case contributionsLoaded([Contribution])
        case rockSelected(RockRecord.ID)
        case labelSelected(String)
        case consentToggled(Bool)
        case submitTapped
        case exportTapped
        case exportFinished(URL)
        case exportFailed
        case exportErrorDismissed
    }

    @Dependency(\.contributionClient) var client
    @Dependency(\.uuid) var uuid
    @Dependency(\.date) var date

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .onAppear:
                return .run { send in
                    await send(.contributionsLoaded(try await client.fetchAll()))
                }

            case let .contributionsLoaded(contributions):
                state.contributions = IdentifiedArray(uniqueElements: contributions)
                return .none

            case let .rockSelected(id):
                guard let rock = state.candidates[id: id], !state.isSubmitted(id) else { return .none }
                state.selectedRockID = id
                state.labelName = rock.name // the app's guess; the user can correct it
                state.hasConsented = false
                return .none

            case let .labelSelected(name):
                guard state.selectedRockID != nil, Self.labelChoices.contains(name) else { return .none }
                state.labelName = name
                return .none

            case let .consentToggled(isOn):
                state.hasConsented = isOn
                return .none

            case .submitTapped:
                guard state.canSubmit, let rock = state.selectedRock, let name = state.labelName else { return .none }
                let contribution = Contribution(
                    id: uuid(),
                    rockID: rock.id,
                    labelName: name,
                    imageData: rock.imageData,
                    status: .pending,
                    dateSubmitted: date()
                )
                state.contributions.append(contribution)
                state.selectedRockID = nil
                state.labelName = nil
                state.hasConsented = false
                state.exportURL = nil // any earlier archive no longer includes this one
                return .run { _ in try await client.insert(contribution) }

            case .exportTapped:
                guard !state.contributions.isEmpty, !state.isExporting else { return .none }
                state.isExporting = true
                let contributions = Array(state.contributions)
                return .run { send in
                    do {
                        await send(.exportFinished(try await client.exportArchive(contributions)))
                    } catch {
                        await send(.exportFailed)
                    }
                }

            case let .exportFinished(url):
                state.isExporting = false
                state.exportURL = url
                return .none

            case .exportFailed:
                state.isExporting = false
                state.didExportFail = true
                return .none

            case .exportErrorDismissed:
                state.didExportFail = false
                return .none
            }
        }
    }
}
