import XCTest
@testable import DONNA

final class DONNAStoreTests: XCTestCase {
    /// `default.store` is shared with other apps on the Mac, which wiped DONNA's data.
    func testMacStoreIsNotTheSharedDefaultFile() {
        let base = URL(fileURLWithPath: "/x/Application Support", isDirectory: true)
        let url = DONNAStore.macURL(in: base)
        XCTAssertNotEqual(url.lastPathComponent, "default.store")
        XCTAssertNotEqual(url.deletingLastPathComponent().standardizedFileURL, base.standardizedFileURL)
    }
}
