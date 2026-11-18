//
//  ContributionEntity.swift
//  PETROiD-Rock-ID
//

import Foundation
import SwiftData

/// SwiftData storage model for `Contribution`. Only `SwiftDataRockStore` touches this type.
@Model
final class ContributionEntity {
    @Attribute(.unique) var id: UUID
    var rockID: UUID
    var labelName: String
    var imageData: Data
    var statusRaw: String
    var dateSubmitted: Date

    init(contribution: Contribution) {
        self.id = contribution.id
        self.rockID = contribution.rockID
        self.labelName = contribution.labelName
        self.imageData = contribution.imageData
        self.statusRaw = contribution.status.rawValue
        self.dateSubmitted = contribution.dateSubmitted
    }
}

extension Contribution {
    init(entity: ContributionEntity) {
        self.init(
            id: entity.id,
            rockID: entity.rockID,
            labelName: entity.labelName,
            imageData: entity.imageData,
            status: Status(rawValue: entity.statusRaw) ?? .pending,
            dateSubmitted: entity.dateSubmitted
        )
    }
}
