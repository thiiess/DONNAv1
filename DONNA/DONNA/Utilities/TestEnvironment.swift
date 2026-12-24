import Foundation

/// Unit tests are hosted by the real app. While they run, the app must not touch the
/// user's database, notifications or the „already shown today" markers.
enum TestEnvironment {
    static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil
        || NSClassFromString("XCTestCase") != nil

    /// See DemoData. Always false in release builds.
    static let isDemo: Bool = {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "donna_demo")
        #else
        false
        #endif
    }()

    /// Nothing outside the app's memory may change.
    static var isIsolated: Bool { isRunningTests || isDemo }
}

/// The one door to Google's model API (R1-22). While tests run, nothing passes unless
/// DONNA_EVAL is set (`TEST_RUNNER_DONNA_EVAL=1 xcodebuild test …`), so a test that happens to
/// reach the model never uses the user's quota or key. Checked before the key is even read.
enum ModelNetworkGate {
    static var isOpen: Bool {
        !TestEnvironment.isRunningTests || ProcessInfo.processInfo.environment["DONNA_EVAL"] != nil
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var stopped = 0
    /// How many requests were stopped so far (tests use it to see that a step needed the model).
    static var blocked: Int { lock.withLock { stopped } }

    static func check() throws {
        guard !isOpen else { return }
        lock.withLock { stopped += 1 }
        throw AssistantError.apiError(400, "blocked: tests run without DONNA_EVAL")
    }
}
