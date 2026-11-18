//
//  ContributionClient.swift
//  PETROiD-Rock-ID
//

import ComposableArchitecture
import Foundation

/// Storage and export for training-set submissions. Nothing here touches the network:
/// a submission only leaves the device when the user shares the exported archive themselves.
struct ContributionClient: Sendable {
    var fetchAll: @Sendable () async throws -> [Contribution]
    var insert: @Sendable (Contribution) async throws -> Void
    var exportArchive: @Sendable ([Contribution]) async throws -> URL
}

extension ContributionClient: DependencyKey {
    static let liveValue = ContributionClient(
        fetchAll: { try await SwiftDataRockStore.shared.fetchContributions() },
        insert: { try await SwiftDataRockStore.shared.insert($0) },
        exportArchive: { try ContributionExporter.makeArchive($0) }
    )

    static let testValue = ContributionClient(
        fetchAll: { [] },
        insert: { _ in },
        exportArchive: { _ in
            reportIssue("ContributionClient.exportArchive is unimplemented")
            return URL(fileURLWithPath: "/dev/null")
        }
    )

    static let previewValue = testValue
}

extension DependencyValues {
    var contributionClient: ContributionClient {
        get { self[ContributionClient.self] }
        set { self[ContributionClient.self] = newValue }
    }
}
