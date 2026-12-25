@testable import BNPasteCore
import XCTest

final class AppMetadataTests: XCTestCase {
    func testAppAboutInfoReadsBundleVersionAndAuthor() {
        let info = AppAboutInfo.from(infoDictionary: [
            "CFBundleDisplayName": "BNPaste",
            "CFBundleShortVersionString": "1.0.9",
            "CFBundleVersion": "10"
        ])

        XCTAssertEqual(info.appName, "BNPaste")
        XCTAssertEqual(info.shortVersion, "1.0.9")
        XCTAssertEqual(info.buildNumber, "10")
        XCTAssertEqual(info.author, "fengli")
        XCTAssertEqual(info.versionDisplayText, "版本 1.0.9")
        XCTAssertEqual(info.authorDisplayText, "作者：fengli")
    }

    func testAppAboutInfoFallbackWhenDictionaryMissing() {
        let info = AppAboutInfo.from(infoDictionary: nil, defaultVersion: "1.0.9")

        XCTAssertEqual(info.appName, "BNPaste")
        XCTAssertEqual(info.versionDisplayText, "版本 1.0.9")
        XCTAssertEqual(info.authorDisplayText, "作者：fengli")
    }
}
