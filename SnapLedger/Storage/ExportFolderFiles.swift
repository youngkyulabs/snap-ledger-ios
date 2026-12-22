import Foundation

/// Lists, writes and deletes files directly inside the storage folder.
enum ExportFolderFiles {
    static func names(in folderURL: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folderURL.path)
    }

    /// Rewrites a CSV file as BOM + header + lines, or deletes it when there are no lines.
    static func replaceCSV(at url: URL, header: String, lines: [String]) throws {
        try coordinate(url, options: .forReplacing) { coordinatedURL in
            guard !lines.isEmpty else {
                if FileManager.default.fileExists(atPath: coordinatedURL.path) {
                    try FileManager.default.removeItem(at: coordinatedURL)
                }
                return
            }
            let contents = "\u{FEFF}" + ([header] + lines).joined(separator: "\n") + "\n"
            try Data(contents.utf8).write(to: coordinatedURL, options: .atomic)
        }
    }

    static func remove(_ url: URL) throws {
        try coordinate(url, options: .forDeleting) { try FileManager.default.removeItem(at: $0) }
    }

    /// Runs `body` under file coordination and rethrows its error.
    private static func coordinate(
        _ url: URL, options: NSFileCoordinator.WritingOptions, _ body: (URL) throws -> Void
    ) throws {
        var coordinationError: NSError?
        var thrown: (any Error)?
        unsafe NSFileCoordinator(filePresenter: nil).coordinate(
            writingItemAt: url, options: options, error: &coordinationError
        ) { coordinatedURL in
            do {
                try body(coordinatedURL)
            } catch {
                thrown = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let thrown { throw thrown }
    }
}
