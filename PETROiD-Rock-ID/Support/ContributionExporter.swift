//
//  ContributionExporter.swift
//  PETROiD-Rock-ID
//

import Foundation

/// Packs submissions into a zip the user can send to reviewers: `images/<Label>/<id>.jpg` plus a
/// `labels.csv`. The folder-per-label layout is exactly what `Tools/train_rock_classifier.swift` reads.
enum ContributionExporter {
    static func csv(for contributions: [Contribution]) -> String {
        let formatter = ISO8601DateFormatter()
        var lines = ["id,label,status,date_submitted,image_path"]
        for c in contributions {
            lines.append([c.id.uuidString, c.labelName, c.status.rawValue, formatter.string(from: c.dateSubmitted), imagePath(for: c)]
                .map(escape).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func imagePath(for c: Contribution) -> String {
        "images/\(c.labelName)/\(c.id.uuidString).jpg"
    }

    static func writeFolder(_ contributions: [Contribution], to root: URL) throws {
        let fileManager = FileManager.default
        for c in contributions {
            let url = root.appendingPathComponent(imagePath(for: c))
            try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try c.imageData.write(to: url)
        }
        try csv(for: contributions).write(to: root.appendingPathComponent("labels.csv"), atomically: true, encoding: .utf8)
    }

    /// Writes the folder to a temp directory and zips it with the system file coordinator.
    static func makeArchive(_ contributions: [Contribution]) throws -> URL {
        let fileManager = FileManager.default
        let folder = fileManager.temporaryDirectory.appendingPathComponent("PETROiD-contributions", isDirectory: true)
        try? fileManager.removeItem(at: folder)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        try writeFolder(contributions, to: folder)

        let destination = fileManager.temporaryDirectory.appendingPathComponent("PETROiD-contributions.zip")
        try? fileManager.removeItem(at: destination)

        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordinationError) { zipURL in
            do { try fileManager.copyItem(at: zipURL, to: destination) } catch { copyError = error }
        }
        if let error = coordinationError ?? copyError { throw error }
        return destination
    }

    private static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
