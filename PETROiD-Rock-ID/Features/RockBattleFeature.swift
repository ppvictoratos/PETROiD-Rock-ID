//
//  RockBattleFeature.swift
//  PETROiD-Rock-ID
//

import ComposableArchitecture
import Foundation

/// Everything the roster/battle screen does, as a pure value-type state machine.
/// Every side effect (clock, uuid, persistence, catalog lookup, coin flip, sound) is a
/// `@Dependency` — nothing here calls `Task.sleep` or `.random()` directly, which is what
/// lets `RockBattleFeatureTests` assert every step exhaustively with `TestStore`.
@Reducer
struct RockBattleFeature {
    static let maxRocks = 3
    static let identifyingDelay: Duration = .seconds(1.6)
    static let battleDelay: Duration = .seconds(0.5)
    static let imageCompressionQuality: Double = 0.8

    @ObservableState
    struct State: Equatable {
        @Presents var contribution: ContributionFeature.State?
        var rocks: IdentifiedArrayOf<RockRecord> = []
        var stagedRockID: RockRecord.ID?
        var isShowingCamera = false
        var isIdentifying = false
        var pendingImageData: Data?
        var isShowingNotARockAlert = false
        /// The photo Vision rejected, kept so the user can override the rejection.
        var rejectedImageData: Data?
        var isPickingOverrideSpecies = false
        var rockPendingDeletion: RockRecord.ID?
        var isBattling = false
        var isOpponentNearby = false
        var battleResult: BattleResult?

        var stagedRock: RockRecord? {
            stagedRockID.flatMap { rocks[id: $0] }
        }
    }

    enum Action: Equatable, Sendable {
        case onAppear
        case rocksLoaded([RockRecord])
        case slotTapped(Int)
        case cameraPresented(Bool)
        case photoCaptured(Data)
        case identificationFinished(species: RockSpecies, imageData: Data, id: UUID, dateAdded: Date)
        case nearbyUpdated(Bool)
        case identificationRejected(Data)
        case notARockAlertDismissed
        case overrideRejectedAsRock
        case overrideSpeciesChosen(String)
        case overrideCancelled
        case deleteRequested(RockRecord.ID)
        case deleteCancelled
        case deleteConfirmed
        case contributeTapped
        case contribution(PresentationAction<ContributionFeature.Action>)
        case battleButtonTapped
        case battleFinished(opponent: RockSpecies, playerWon: Bool, resultID: UUID)
        case battleResultDismissed
    }

    private enum CancelID: Hashable {
        case identify
        case battle
        case nearby
    }

    @Dependency(\.rockCatalog) var rockCatalog
    @Dependency(\.rockPersistence) var persistence
    @Dependency(\.battleCoin) var battleCoin
    @Dependency(\.soundClient) var soundClient
    @Dependency(\.nearbyClient) var nearbyClient
    @Dependency(\.imageClassifier) var imageClassifier
    @Dependency(\.rockTypeClassifier) var rockTypeClassifier
    @Dependency(\.continuousClock) var clock
    @Dependency(\.uuid) var uuid
    @Dependency(\.date) var date

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .onAppear:
                return .merge(
                    .run { send in
                        let rocks = try await persistence.fetchAll()
                        await send(.rocksLoaded(rocks))
                    },
                    .run { send in
                        for await isNearby in nearbyClient.opponentPresence() {
                            await send(.nearbyUpdated(isNearby))
                        }
                    }
                    .cancellable(id: CancelID.nearby, cancelInFlight: true)
                )

            case let .nearbyUpdated(isNearby):
                state.isOpponentNearby = isNearby
                return .none

            case let .rocksLoaded(rocks):
                state.rocks = IdentifiedArray(uniqueElements: rocks)
                return .none

            case let .slotTapped(index):
                if index < state.rocks.count {
                    let rock = state.rocks[index]
                    state.stagedRockID = state.stagedRockID == rock.id ? nil : rock.id
                } else if index == state.rocks.count && index < Self.maxRocks {
                    state.isShowingCamera = true
                }
                return .none

            case let .cameraPresented(isPresented):
                state.isShowingCamera = isPresented
                return .none

            case let .photoCaptured(imageData):
                state.isShowingCamera = false
                state.pendingImageData = imageData
                state.rejectedImageData = nil
                state.isIdentifying = true
                let newID = uuid()
                let capturedDate = date()
                return .run { send in
                    try await clock.sleep(for: Self.identifyingDelay)
                    let species: RockSpecies
                    switch await imageClassifier.classify(imageData) {
                    case .rock: species = await rockTypeClassifier.identify(imageData) ?? rockCatalog.identify()
                    case .person: species = .homosapien
                    case .scissors: species = .scissors
                    case .notARock:
                        await send(.identificationRejected(imageData))
                        return
                    }
                    await send(.identificationFinished(species: species, imageData: imageData, id: newID, dateAdded: capturedDate))
                }
                .cancellable(id: CancelID.identify)

            case let .identificationFinished(species, imageData, id, dateAdded):
                let rock = RockRecord(
                    id: id,
                    name: species.name,
                    mohsMin: species.mohsMin,
                    mohsMax: species.mohsMax,
                    hardnessValue: species.hardnessValue,
                    imageData: imageData,
                    wins: 0,
                    dateAdded: dateAdded
                )
                state.rocks.append(rock)
                state.stagedRockID = rock.id
                state.pendingImageData = nil
                state.isIdentifying = false
                return .run { _ in try await persistence.insert(rock) }

            case let .identificationRejected(imageData):
                state.pendingImageData = nil
                state.rejectedImageData = imageData
                state.isIdentifying = false
                state.isShowingNotARockAlert = true
                return .none

            case .notARockAlertDismissed:
                state.isShowingNotARockAlert = false
                return .none

            case .overrideRejectedAsRock:
                guard state.rejectedImageData != nil, state.rocks.count < Self.maxRocks else {
                    state.rejectedImageData = nil
                    return .none
                }
                state.isShowingNotARockAlert = false
                state.isPickingOverrideSpecies = true
                return .none

            case let .overrideSpeciesChosen(name):
                guard let imageData = state.rejectedImageData,
                      let species = RockSpecies.catalog.first(where: { $0.name == name }) else { return .none }
                state.rejectedImageData = nil
                state.isPickingOverrideSpecies = false
                // Same path as a successful identification: the rock joins the roster and is saved.
                return .send(.identificationFinished(
                    species: species,
                    imageData: imageData,
                    id: uuid(),
                    dateAdded: date()
                ))

            case .overrideCancelled:
                state.rejectedImageData = nil
                state.isPickingOverrideSpecies = false
                return .none

            case let .deleteRequested(id):
                guard state.rocks[id: id] != nil else { return .none }
                state.rockPendingDeletion = id
                return .none

            case .deleteCancelled:
                state.rockPendingDeletion = nil
                return .none

            case .deleteConfirmed:
                guard let id = state.rockPendingDeletion else { return .none }
                state.rockPendingDeletion = nil
                state.rocks.remove(id: id)
                if state.stagedRockID == id {
                    state.stagedRockID = nil
                }
                return .run { _ in try await persistence.delete(id) }

            case .contributeTapped:
                state.contribution = ContributionFeature.State(
                    candidates: IdentifiedArray(uniqueElements: state.rocks.filter(ContributionFeature.isContributable))
                )
                return .none

            case .contribution:
                return .none

            case .battleButtonTapped:
                guard let playerRock = state.stagedRock, state.isOpponentNearby, !state.isBattling else { return .none }
                state.isBattling = true
                let playerHardness = playerRock.hardnessValue
                let resultID = uuid()
                return .run { send in
                    try await clock.sleep(for: Self.battleDelay)
                    let opponent = rockCatalog.randomOpponent()
                    let playerWon = playerHardness == opponent.hardnessValue
                        ? battleCoin.flip()
                        : playerHardness > opponent.hardnessValue
                    await send(.battleFinished(opponent: opponent, playerWon: playerWon, resultID: resultID))
                }
                .cancellable(id: CancelID.battle)

            case let .battleFinished(opponent, playerWon, resultID):
                state.isBattling = false

                guard let stagedID = state.stagedRockID, var player = state.rocks[id: stagedID] else {
                    return .run { _ in await soundClient.playCrack() }
                }
                if playerWon {
                    player.wins += 1
                    state.rocks[id: stagedID] = player
                }

                state.battleResult = BattleResult(
                    id: resultID,
                    playerName: player.name,
                    playerImageData: player.imageData,
                    playerHardnessLabel: player.hardnessLabel,
                    opponentName: opponent.name,
                    opponentHardnessLabel: opponent.hardnessLabel,
                    playerWon: playerWon
                )

                // The crack sound plays on the impact frame of BattleResultView, not here.
                return .run { _ in try await persistence.update(player) }

            case .battleResultDismissed:
                state.battleResult = nil
                return .none
            }
        }
        .ifLet(\.$contribution, action: \.contribution) {
            ContributionFeature()
        }
    }
}
