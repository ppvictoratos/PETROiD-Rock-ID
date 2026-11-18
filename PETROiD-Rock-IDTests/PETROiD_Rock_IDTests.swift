//
//  PETROiD_Rock_IDTests.swift
//  PETROiD-Rock-IDTests
//

import ComposableArchitecture
import XCTest
@testable import PETROiD_Rock_ID

// MARK: - Fixtures

private let granite = RockSpecies(name: "Granite", mohsMin: 6, mohsMax: 7)
private let basalt = RockSpecies(name: "Basalt", mohsMin: 5, mohsMax: 6)
private let shale = RockSpecies(name: "Shale", mohsMin: 2, mohsMax: 3)

extension RockRecord {
    static func fixture(
        id: UUID = UUID(0),
        name: String = "Granite",
        mohsMin: Double = 6,
        mohsMax: Double = 7,
        imageData: Data = Data([0xAA]),
        wins: Int = 0,
        dateAdded: Date = Date(timeIntervalSince1970: 0)
    ) -> RockRecord {
        RockRecord(
            id: id,
            name: name,
            mohsMin: mohsMin,
            mohsMax: mohsMax,
            hardnessValue: (mohsMin + mohsMax) / 2,
            imageData: imageData,
            wins: wins,
            dateAdded: dateAdded
        )
    }
}

extension UUID {
    /// Small, readable stand-in for the incrementing UUIDs `DependencyValues.uuid` hands out in tests.
    init(_ int: Int) {
        self = UUID(uuidString: "00000000-0000-0000-0000-\(String(format: "%012x", int))")!
    }
}

// MARK: - Model-level tests

final class RockModelTests: XCTestCase {
    func testRockHardnessLabel() {
        XCTAssertEqual(RockRecord.fixture(mohsMin: 6, mohsMax: 7).hardnessLabel, "6-7")
        XCTAssertEqual(RockRecord.fixture(mohsMin: 10, mohsMax: 10).hardnessLabel, "10")
    }

    func testRockSpeciesCatalogIsWellFormed() {
        XCTAssertGreaterThan(RockSpecies.catalog.count, 0, "Catalog must not be empty")
        for species in RockSpecies.catalog {
            XCTAssertFalse(species.name.isEmpty)
            XCTAssertGreaterThanOrEqual(species.mohsMin, 1)
            XCTAssertLessThanOrEqual(species.mohsMax, 10)
            XCTAssertGreaterThanOrEqual(species.mohsMax, species.mohsMin)
        }
    }
}

final class ImageClassificationTests: XCTestCase {
    func testRocksLabelIsARock() {
        XCTAssertEqual(ImageClassification(observations: [("rocks", 0.6), ("outdoor", 0.3)]), .rock)
    }

    func testPersonWinsOverWeakRockSignal() {
        XCTAssertEqual(ImageClassification(observations: [("people", 0.9), ("rocks", 0.2)]), .person)
    }

    func testPersonHoldingRockCountsAsRockWhenRockIsStronger() {
        XCTAssertEqual(ImageClassification(observations: [("people", 0.55), ("rocks", 0.8)]), .rock)
    }

    func testScissors() {
        XCTAssertEqual(ImageClassification(observations: [("scissors", 0.7)]), .scissors)
    }

    func testUnrelatedPhotoIsNotARock() {
        XCTAssertEqual(ImageClassification(observations: [("adult_cat", 0.9), ("rocks", 0.01)]), .notARock)
        XCTAssertEqual(ImageClassification(observations: []), .notARock)
    }
}

// MARK: - RockBattleFeature: exhaustive TestStore coverage
//
// Every dependency the reducer touches — clock, uuid, date, the rock catalog, the battle
// coin flip, persistence, sound — is overridden here. Nothing is random, nothing sleeps for
// real, and every intermediate state mutation is asserted exactly. This is "exhaustive"
// testing: the default TestStore config fails the test if any state change or effect isn't
// accounted for in a `store.send`/`store.receive` step.
@MainActor
final class RockBattleFeatureTests: XCTestCase {

    func testOnAppearLoadsPersistedRocks() async {
        let saved = [RockRecord.fixture(id: UUID(1), name: "Basalt")]
        let store = TestStore(initialState: RockBattleFeature.State()) {
            RockBattleFeature()
        } withDependencies: {
            $0.rockPersistence.fetchAll = { saved }
        }

        await store.send(.onAppear)
        await store.receive(\.rocksLoaded) {
            $0.rocks = IdentifiedArray(uniqueElements: saved)
        }
    }

    func testTappingEmptySlotPresentsCamera() async {
        let store = TestStore(initialState: RockBattleFeature.State()) {
            RockBattleFeature()
        }

        await store.send(.slotTapped(0)) {
            $0.isShowingCamera = true
        }
    }

    func testTappingLockedSlotDoesNothing() async {
        // Only one empty slot is ever active — slot 1 is locked until slot 0 is filled.
        let store = TestStore(initialState: RockBattleFeature.State()) {
            RockBattleFeature()
        }

        await store.send(.slotTapped(1))
    }

    func testTappingFilledSlotStagesAndUnstagesIt() async {
        let rock = RockRecord.fixture(id: UUID(1))
        var initialState = RockBattleFeature.State()
        initialState.rocks = [rock]

        let store = TestStore(initialState: initialState) {
            RockBattleFeature()
        }

        await store.send(.slotTapped(0)) {
            $0.stagedRockID = rock.id
        }
        await store.send(.slotTapped(0)) {
            $0.stagedRockID = nil
        }
    }

    func testFullIdentificationFlow() async {
        let clock = TestClock()
        let fixedID = UUID(42)
        let fixedDate = Date(timeIntervalSince1970: 1_000)
        let imageData = Data([0x01, 0x02])

        let store = TestStore(initialState: RockBattleFeature.State()) {
            RockBattleFeature()
        } withDependencies: {
            $0.continuousClock = clock
            $0.uuid = .constant(fixedID)
            $0.date = .constant(fixedDate)
            $0.imageClassifier.classify = { _ in .rock }
            $0.rockTypeClassifier.identify = { _ in nil }
            $0.rockCatalog.identify = { granite }
            $0.rockPersistence.insert = { _ in }
        }

        await store.send(.cameraPresented(true)) {
            $0.isShowingCamera = true
        }

        await store.send(.photoCaptured(imageData)) {
            $0.isShowingCamera = false
            $0.isIdentifying = true
            $0.pendingImageData = imageData
        }

        await clock.advance(by: RockBattleFeature.identifyingDelay)

        await store.receive(\.identificationFinished) {
            $0.isIdentifying = false
            $0.pendingImageData = nil
            let expected = RockRecord(
                id: fixedID,
                name: granite.name,
                mohsMin: granite.mohsMin,
                mohsMax: granite.mohsMax,
                hardnessValue: granite.hardnessValue,
                imageData: imageData,
                wins: 0,
                dateAdded: fixedDate
            )
            $0.rocks = [expected]
            $0.stagedRockID = fixedID
        }
    }

    private func identify(as classification: ImageClassification) async -> TestStore<RockBattleFeature.State, RockBattleFeature.Action> {
        let clock = TestClock()
        let store = TestStore(initialState: RockBattleFeature.State()) {
            RockBattleFeature()
        } withDependencies: {
            $0.continuousClock = clock
            $0.uuid = .constant(UUID(42))
            $0.date = .constant(Date(timeIntervalSince1970: 1_000))
            $0.imageClassifier.classify = { _ in classification }
            $0.rockTypeClassifier.identify = { _ in nil }
            $0.rockCatalog.identify = { granite }
            $0.rockPersistence.insert = { _ in }
        }
        await store.send(.photoCaptured(Data([1]))) {
            $0.isIdentifying = true
            $0.pendingImageData = Data([1])
        }
        await clock.advance(by: RockBattleFeature.identifyingDelay)
        return store
    }

    func testPersonPhotoIsLabeledHomosapien() async {
        let store = await identify(as: .person)
        await store.receive(\.identificationFinished) {
            $0.isIdentifying = false
            $0.pendingImageData = nil
            $0.rocks = [RockRecord(id: UUID(42), name: "Homosapien", mohsMin: 1, mohsMax: 1, hardnessValue: 1,
                                   imageData: Data([1]), wins: 0, dateAdded: Date(timeIntervalSince1970: 1_000))]
            $0.stagedRockID = UUID(42)
        }
    }

    func testScissorsPhotoIsLabeledScissors() async {
        let store = await identify(as: .scissors)
        await store.receive(\.identificationFinished) {
            $0.isIdentifying = false
            $0.pendingImageData = nil
            $0.rocks = [RockRecord(id: UUID(42), name: "Scissors", mohsMin: 1, mohsMax: 1, hardnessValue: 1,
                                   imageData: Data([1]), wins: 0, dateAdded: Date(timeIntervalSince1970: 1_000))]
            $0.stagedRockID = UUID(42)
        }
    }

    func testNonRockPhotoIsRejectedAndNotSaved() async {
        let store = await identify(as: .notARock)
        await store.receive(\.identificationRejected) {
            $0.isIdentifying = false
            $0.pendingImageData = nil
            $0.isShowingNotARockAlert = true
        }
        await store.send(.notARockAlertDismissed) { $0.isShowingNotARockAlert = false }
    }

    func testEasterEggsAlwaysLoseToEveryCatalogRock() {
        for egg in [RockSpecies.homosapien, .scissors] {
            for rock in RockSpecies.catalog {
                XCTAssertLessThan(egg.hardnessValue, rock.hardnessValue, "\(egg.name) must lose to \(rock.name)")
            }
        }
    }

    func testRockTypeModelResultTakesPrecedenceOverCatalogFallback() async {
        let clock = TestClock()
        let store = TestStore(initialState: RockBattleFeature.State()) {
            RockBattleFeature()
        } withDependencies: {
            $0.continuousClock = clock
            $0.uuid = .constant(UUID(42))
            $0.date = .constant(Date(timeIntervalSince1970: 1_000))
            $0.imageClassifier.classify = { _ in .rock }
            $0.rockTypeClassifier.identify = { _ in basalt }
            $0.rockCatalog.identify = { XCTFail("fallback should not run when the model answers"); return granite }
            $0.rockPersistence.insert = { _ in }
        }
        await store.send(.photoCaptured(Data([1]))) {
            $0.isIdentifying = true
            $0.pendingImageData = Data([1])
        }
        await clock.advance(by: RockBattleFeature.identifyingDelay)
        await store.receive(\.identificationFinished) {
            $0.isIdentifying = false
            $0.pendingImageData = nil
            $0.rocks = [RockRecord(id: UUID(42), name: "Basalt", mohsMin: 5, mohsMax: 6, hardnessValue: 5.5,
                                   imageData: Data([1]), wins: 0, dateAdded: Date(timeIntervalSince1970: 1_000))]
            $0.stagedRockID = UUID(42)
        }
    }

    func testModelLabelMatchingIsCaseInsensitiveAndIgnoresUnknownLabels() {
        XCTAssertEqual(RockSpecies.match(label: "basalt")?.name, "Basalt")
        XCTAssertNil(RockSpecies.match(label: "Moonrock"), "labels outside the catalog are ignored")
    }

    func testCancelingCameraDoesNotStartIdentification() async {
        let store = TestStore(initialState: RockBattleFeature.State()) {
            RockBattleFeature()
        }

        await store.send(.slotTapped(0)) {
            $0.isShowingCamera = true
        }
        await store.send(.cameraPresented(false)) {
            $0.isShowingCamera = false
        }
    }

    func testBattleWonByHigherHardnessNoCoinFlipNeeded() async {
        let clock = TestClock()
        let rock = RockRecord.fixture(id: UUID(1), name: "Granite", mohsMin: 6, mohsMax: 7) // hardness 6.5
        var initialState = RockBattleFeature.State()
        initialState.rocks = [rock]
        initialState.stagedRockID = rock.id
        initialState.isOpponentNearby = true

        let store = TestStore(initialState: initialState) {
            RockBattleFeature()
        } withDependencies: {
            $0.continuousClock = clock
            $0.uuid = .constant(UUID(99))
            $0.rockCatalog.randomOpponent = { shale } // hardness 2.5 — player should win outright
            $0.battleCoin.flip = { XCTFail("coin flip should not be consulted on a clear win"); return false }
            $0.soundClient.playCrack = {}
            $0.rockPersistence.update = { _ in }
        }

        await store.send(.battleButtonTapped) {
            $0.isBattling = true
        }

        await clock.advance(by: RockBattleFeature.battleDelay)

        await store.receive(\.battleFinished) {
            $0.isBattling = false
            $0.rocks[id: rock.id]?.wins = 1
            $0.battleResult = BattleResult(
                id: UUID(99),
                playerName: "Granite",
                playerHardnessLabel: "6-7",
                opponentName: shale.name,
                opponentHardnessLabel: shale.hardnessLabel,
                playerWon: true
            )
        }
    }

    func testBattleLostByLowerHardness() async {
        let clock = TestClock()
        let rock = RockRecord.fixture(id: UUID(1), name: "Shale", mohsMin: 2, mohsMax: 3)
        var initialState = RockBattleFeature.State()
        initialState.rocks = [rock]
        initialState.stagedRockID = rock.id
        initialState.isOpponentNearby = true

        let store = TestStore(initialState: initialState) {
            RockBattleFeature()
        } withDependencies: {
            $0.continuousClock = clock
            $0.uuid = .constant(UUID(100))
            $0.rockCatalog.randomOpponent = { granite }
            $0.soundClient.playCrack = {}
            $0.rockPersistence.update = { _ in }
        }

        await store.send(.battleButtonTapped) {
            $0.isBattling = true
        }
        await clock.advance(by: RockBattleFeature.battleDelay)
        await store.receive(\.battleFinished) {
            $0.isBattling = false
            // No win increment on a loss.
            $0.battleResult = BattleResult(
                id: UUID(100),
                playerName: "Shale",
                playerHardnessLabel: "2-3",
                opponentName: granite.name,
                opponentHardnessLabel: granite.hardnessLabel,
                playerWon: false
            )
        }
    }

    func testTiedHardnessDefersToCoinFlip() async {
        let clock = TestClock()
        // Both 6-7 → identical hardnessValue of 6.5, so the coin flip decides.
        let rock = RockRecord.fixture(id: UUID(1), name: "Granite", mohsMin: 6, mohsMax: 7)
        var initialState = RockBattleFeature.State()
        initialState.rocks = [rock]
        initialState.stagedRockID = rock.id
        initialState.isOpponentNearby = true

        let store = TestStore(initialState: initialState) {
            RockBattleFeature()
        } withDependencies: {
            $0.continuousClock = clock
            $0.uuid = .constant(UUID(7))
            $0.rockCatalog.randomOpponent = { RockSpecies(name: "Gneiss", mohsMin: 6, mohsMax: 7) }
            $0.battleCoin.flip = { true } // force the win branch of the tie-break
            $0.soundClient.playCrack = {}
            $0.rockPersistence.update = { _ in }
        }

        await store.send(.battleButtonTapped) {
            $0.isBattling = true
        }
        await clock.advance(by: RockBattleFeature.battleDelay)
        await store.receive(\.battleFinished) {
            $0.isBattling = false
            $0.rocks[id: rock.id]?.wins = 1
            $0.battleResult = BattleResult(
                id: UUID(7),
                playerName: "Granite",
                playerHardnessLabel: "6-7",
                opponentName: "Gneiss",
                opponentHardnessLabel: "6-7",
                playerWon: true
            )
        }
    }

    func testNearbyPresenceStreamUpdatesState() async {
        let store = TestStore(initialState: RockBattleFeature.State()) {
            RockBattleFeature()
        } withDependencies: {
            $0.rockPersistence.fetchAll = { [] }
            $0.nearbyClient.opponentPresence = {
                AsyncStream { continuation in
                    continuation.yield(true)
                    continuation.yield(false)
                    continuation.finish()
                }
            }
        }

        await store.send(.onAppear)
        await store.receive(\.rocksLoaded)
        await store.receive(\.nearbyUpdated) { $0.isOpponentNearby = true }
        await store.receive(\.nearbyUpdated) { $0.isOpponentNearby = false }
    }

    func testBattleButtonTappedWithNoOpponentNearbyDoesNothing() async {
        let rock = RockRecord.fixture(id: UUID(1))
        var initialState = RockBattleFeature.State()
        initialState.rocks = [rock]
        initialState.stagedRockID = rock.id // staged, but isOpponentNearby stays false

        let store = TestStore(initialState: initialState) {
            RockBattleFeature()
        }

        await store.send(.battleButtonTapped)
    }

    func testBattleButtonTappedWithNoStagedRockDoesNothing() async {
        let store = TestStore(initialState: RockBattleFeature.State()) {
            RockBattleFeature()
        }

        await store.send(.battleButtonTapped)
    }

    func testDismissingBattleResultClearsIt() async {
        var initialState = RockBattleFeature.State()
        initialState.battleResult = BattleResult(
            id: UUID(1),
            playerName: "Granite",
            playerHardnessLabel: "6-7",
            opponentName: "Shale",
            opponentHardnessLabel: "2-3",
            playerWon: true
        )

        let store = TestStore(initialState: initialState) {
            RockBattleFeature()
        }

        await store.send(.battleResultDismissed) {
            $0.battleResult = nil
        }
    }
}

// MARK: - Contributing to the training set

extension Contribution {
    static func fixture(
        id: UUID = UUID(50),
        rockID: UUID = UUID(1),
        labelName: String = "Granite",
        status: Status = .pending
    ) -> Contribution {
        Contribution(id: id, rockID: rockID, labelName: labelName, imageData: Data([0xAA]), status: status,
                     dateSubmitted: Date(timeIntervalSince1970: 1_000))
    }
}

/// Minimal thread-safe box so a `@Sendable` dependency closure can record what it was called with.
private final class Recorder<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Value] = []
    func append(_ value: Value) { lock.lock(); storage.append(value); lock.unlock() }
    var values: [Value] { lock.lock(); defer { lock.unlock() }; return storage }
}

@MainActor
final class ContributionFeatureTests: XCTestCase {
    private func state(rocks: [RockRecord] = [.fixture(id: UUID(1))]) -> ContributionFeature.State {
        ContributionFeature.State(candidates: IdentifiedArray(uniqueElements: rocks))
    }

    func testOnAppearLoadsSavedSubmissions() async {
        let saved = [Contribution.fixture()]
        let store = TestStore(initialState: state()) {
            ContributionFeature()
        } withDependencies: {
            $0.contributionClient.fetchAll = { saved }
        }
        await store.send(.onAppear)
        await store.receive(\.contributionsLoaded) { $0.contributions = IdentifiedArray(uniqueElements: saved) }
    }

    func testSelectingRockPrefillsTheAppsGuessAndResetsConsent() async {
        let store = TestStore(initialState: state()) { ContributionFeature() }
        await store.send(.rockSelected(UUID(1))) {
            $0.selectedRockID = UUID(1)
            $0.labelName = "Granite"
        }
    }

    func testUserCanCorrectTheLabelButOnlyToCatalogRocks() async {
        var initial = state()
        initial.selectedRockID = UUID(1)
        initial.labelName = "Granite"
        let store = TestStore(initialState: initial) { ContributionFeature() }
        await store.send(.labelSelected("Basalt")) { $0.labelName = "Basalt" }
        await store.send(.labelSelected("Moonrock")) // ignored
    }

    func testCannotSubmitWithoutConsent() async {
        var initial = state()
        initial.selectedRockID = UUID(1)
        initial.labelName = "Granite"
        let store = TestStore(initialState: initial) { ContributionFeature() }
        await store.send(.submitTapped) // no consent -> nothing happens
    }

    func testSubmitQueuesPendingContributionAndPersistsIt() async {
        let inserted = Recorder<Contribution>()
        var initial = state()
        initial.selectedRockID = UUID(1)
        initial.labelName = "Basalt" // user corrected the app's guess
        initial.hasConsented = true
        let store = TestStore(initialState: initial) {
            ContributionFeature()
        } withDependencies: {
            $0.uuid = .constant(UUID(50))
            $0.date = .constant(Date(timeIntervalSince1970: 1_000))
            $0.contributionClient.insert = { inserted.append($0) }
        }
        await store.send(.submitTapped) {
            $0.contributions = [.fixture(id: UUID(50), rockID: UUID(1), labelName: "Basalt", status: .pending)]
            $0.selectedRockID = nil
            $0.labelName = nil
            $0.hasConsented = false
        }
        await store.finish()
        XCTAssertEqual(inserted.values.map(\.labelName), ["Basalt"])
        XCTAssertEqual(inserted.values.first?.status, .pending)
    }

    func testAlreadySubmittedRockCannotBeSelectedAgain() async {
        var initial = state()
        initial.contributions = [.fixture(rockID: UUID(1))]
        let store = TestStore(initialState: initial) { ContributionFeature() }
        await store.send(.rockSelected(UUID(1))) // ignored
    }

    func testExportSuccessAndInvalidatedBySubmittingMore() async {
        let url = URL(fileURLWithPath: "/tmp/x.zip")
        var initial = state(rocks: [.fixture(id: UUID(1)), .fixture(id: UUID(2))])
        initial.contributions = [.fixture(rockID: UUID(1))]
        let store = TestStore(initialState: initial) {
            ContributionFeature()
        } withDependencies: {
            $0.contributionClient.exportArchive = { _ in url }
            $0.contributionClient.insert = { _ in }
            $0.uuid = .constant(UUID(51))
            $0.date = .constant(Date(timeIntervalSince1970: 1_000))
        }
        await store.send(.exportTapped) { $0.isExporting = true }
        await store.receive(\.exportFinished) { $0.isExporting = false; $0.exportURL = url }

        await store.send(.rockSelected(UUID(2))) { $0.selectedRockID = UUID(2); $0.labelName = "Granite" }
        await store.send(.consentToggled(true)) { $0.hasConsented = true }
        await store.send(.submitTapped) {
            $0.contributions.append(.fixture(id: UUID(51), rockID: UUID(2)))
            $0.selectedRockID = nil
            $0.labelName = nil
            $0.hasConsented = false
            $0.exportURL = nil // stale archive dropped
        }
    }

    func testExportFailureIsReported() async {
        struct Boom: Error {}
        var initial = state()
        initial.contributions = [.fixture()]
        let store = TestStore(initialState: initial) {
            ContributionFeature()
        } withDependencies: {
            $0.contributionClient.exportArchive = { _ in throw Boom() }
        }
        await store.send(.exportTapped) { $0.isExporting = true }
        await store.receive(\.exportFailed) { $0.isExporting = false; $0.didExportFail = true }
        await store.send(.exportErrorDismissed) { $0.didExportFail = false }
    }

    func testEasterEggsAreNotContributable() {
        XCTAssertTrue(ContributionFeature.isContributable(.fixture(name: "Granite")))
        XCTAssertFalse(ContributionFeature.isContributable(.fixture(name: "Homosapien")))
        XCTAssertFalse(ContributionFeature.isContributable(.fixture(name: "Scissors")))
    }

    func testContributeTappedOnMainScreenOffersOnlyRealRocks() async {
        var initial = RockBattleFeature.State()
        initial.rocks = [.fixture(id: UUID(1), name: "Granite"), .fixture(id: UUID(2), name: "Homosapien")]
        let store = TestStore(initialState: initial) { RockBattleFeature() }
        await store.send(.contributeTapped) {
            $0.contribution = ContributionFeature.State(candidates: [.fixture(id: UUID(1), name: "Granite")])
        }
    }
}

final class ContributionExporterTests: XCTestCase {
    func testCSVHasHeaderRowsAndEscapesFields() {
        let csv = ContributionExporter.csv(for: [
            .fixture(id: UUID(50), labelName: "Granite"),
            .fixture(id: UUID(51), labelName: "We, \"odd\"", status: .approved),
        ])
        let lines = csv.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines[0], "id,label,status,date_submitted,image_path")
        XCTAssertTrue(lines[1].contains(",Granite,pending,"))
        XCTAssertTrue(lines[2].contains("\"We, \"\"odd\"\"\""))
    }

    func testFolderLayoutMatchesTrainingScriptAndArchiveIsBuilt() throws {
        let c = Contribution.fixture(id: UUID(50), labelName: "Basalt")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("exporter-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        try ContributionExporter.writeFolder([c], to: root)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("images/Basalt/\(c.id.uuidString).jpg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("labels.csv").path))

        let zip = try ContributionExporter.makeArchive([c])
        let size = (try FileManager.default.attributesOfItem(atPath: zip.path)[.size] as? Int) ?? 0
        XCTAssertGreaterThan(size, 0)
    }
}
