// Trains the on-device rock-type classifier with Create ML (macOS only).
//
// Usage:
//   swift Tools/train_rock_classifier.swift <dataset-dir> <output.mlmodel>
//
// <dataset-dir> holds one sub-folder per rock type, named exactly like the catalog entries in
// RockSpecies.swift (Granite, Basalt, Limestone, ...), each full of photos of that rock. Aim for
// at least ~50 varied photos per type (lighting, angle, wet/dry, background).
// Then add the output as `RockTypeClassifier.mlmodel` to the app target.

import CreateML
import Foundation

guard CommandLine.arguments.count == 3 else {
    print("usage: train_rock_classifier.swift <dataset-dir> <output.mlmodel>")
    exit(1)
}
let dataset = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])

// Phone photos vary in angle, lighting and framing, so augment and train longer than the defaults.
let parameters = MLImageClassifier.ModelParameters(
    validation: .split(strategy: .automatic),
    maxIterations: 100,
    augmentation: [.crop, .rotation, .blur, .exposure, .noise, .flip],
    algorithm: .transferLearning(featureExtractor: .scenePrint(revision: 2), classifier: .logisticRegressor)
)
let classifier = try MLImageClassifier(trainingData: .labeledDirectories(at: dataset), parameters: parameters)
print("Training accuracy: \(100 - classifier.trainingMetrics.classificationError * 100)%")
print("Validation accuracy: \(100 - classifier.validationMetrics.classificationError * 100)%")
try classifier.write(to: output)
print("Wrote \(output.path)")
