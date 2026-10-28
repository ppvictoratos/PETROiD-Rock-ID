//
//  RockTypeClassifierClient.swift
//  PETROiD-Rock-ID
//

import ComposableArchitecture
import CoreML
import Foundation
import Vision

/// Names the rock type in a photo using a custom Core ML image classifier run through Vision.
/// Returns nil when no model is bundled or it isn't confident, so the caller can fall back.
///
/// To enable: train a model with `Tools/train_rock_classifier.swift` and drop the resulting
/// `RockTypeClassifier.mlmodel` into the app target — Xcode compiles it into the bundle and this
/// client picks it up with no code change.
struct RockTypeClassifierClient: Sendable {
    var identify: @Sendable (Data) async -> RockSpecies?
}

extension RockTypeClassifierClient: DependencyKey {
    static let modelName = "RockTypeClassifier"

    /// Loaded once; nil when the model hasn't been added to the app yet.
    private static let model: VNCoreMLModel? = {
        guard let url = Bundle.main.url(forResource: modelName, withExtension: "mlmodelc"),
              let mlModel = try? MLModel(contentsOf: url) else { return nil }
        return try? VNCoreMLModel(for: mlModel)
    }()

    static let liveValue = RockTypeClassifierClient(identify: { data in
        guard let model else { return nil }
        let request = VNCoreMLRequest(model: model)
        request.imageCropAndScaleOption = .centerCrop
        let handler = VNImageRequestHandler(data: data)
        let observations: [VNClassificationObservation] = await Task.detached {
            (try? handler.perform([request])).flatMap { _ in request.results as? [VNClassificationObservation] } ?? []
        }.value
        guard let top = observations.max(by: { $0.confidence < $1.confidence }) else { return nil }
        return RockSpecies.match(label: top.identifier, confidence: Double(top.confidence))
    })

    static let testValue = RockTypeClassifierClient(identify: { _ in
        reportIssue("RockTypeClassifierClient.identify is unimplemented")
        return nil
    })
}

extension RockSpecies {
    static let minimumTypeConfidence = 0.5

    /// Maps a model label (the training folder name) to a catalog species, case-insensitively.
    /// Unknown labels or low confidence return nil rather than guessing.
    static func match(label: String, confidence: Double) -> RockSpecies? {
        guard confidence >= minimumTypeConfidence else { return nil }
        return catalog.first { $0.name.caseInsensitiveCompare(label) == .orderedSame }
    }
}

extension DependencyValues {
    var rockTypeClassifier: RockTypeClassifierClient {
        get { self[RockTypeClassifierClient.self] }
        set { self[RockTypeClassifierClient.self] = newValue }
    }
}
