//
//  Contribution.swift
//  PETROiD-Rock-ID
//

import Foundation

/// A rock photo the user has identified and offered for the training set. It starts `pending`;
/// only a reviewer decision (imported later) moves it to `approved` or `rejected`.
struct Contribution: Equatable, Identifiable, Sendable {
    enum Status: String, Sendable, CaseIterable {
        case pending, approved, rejected
    }

    let id: UUID
    let rockID: UUID
    var labelName: String
    var imageData: Data
    var status: Status
    var dateSubmitted: Date
}
