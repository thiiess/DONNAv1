import Foundation
import SwiftData

/// Where DONNA keeps its database.
///
/// DONNA is not sandboxed on the Mac, so SwiftData's default location is the shared file
/// `~/Library/Application Support/default.store`. Every other non-sandboxed SwiftData app
/// uses it too and migrates it to its own schema, which drops DONNA's tables (Cork did
/// this on 15.12.2026). On the Mac DONNA therefore has its own folder. iOS gives every app
/// its own container, so the default location stays and existing data is kept.
enum DONNAStore {

    static func configuration(schema: Schema) throws -> ModelConfiguration {
        if TestEnvironment.isRunningTests {
            return ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        }
        #if os(macOS)
        let url = macURL(in: .applicationSupportDirectory)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return ModelConfiguration(schema: schema, url: url)
        #else
        return ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        #endif
    }

    static func macURL(in applicationSupport: URL) -> URL {
        applicationSupport
            .appending(path: "com.thieskleber.donna.DONNA", directoryHint: .isDirectory)
            .appending(path: "DONNA.store")
    }
}
