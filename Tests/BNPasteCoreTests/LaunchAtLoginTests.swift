import BNPasteCore
import Foundation
import XCTest

final class LaunchAtLoginTests: XCTestCase {
    func testLaunchAtLoginStateProperties() {
        XCTAssertTrue(LaunchAtLoginState.enabled.isOn)
        XCTAssertTrue(LaunchAtLoginState.requiresApproval.isOn)
        XCTAssertFalse(LaunchAtLoginState.disabled.isOn)
        XCTAssertFalse(LaunchAtLoginState.enabled.statusDescription.isEmpty)
        XCTAssertFalse(LaunchAtLoginState.requiresApproval.statusDescription.isEmpty)
        XCTAssertFalse(LaunchAtLoginState.disabled.statusDescription.isEmpty)
    }

    func testLaunchAgentPlistBuilderEncodesValidXMLPlist() throws {
        let executablePath = "/Applications/BNPaste.app/Contents/MacOS/BNPaste"
        let data = try LaunchAgentPlistBuilder.encodePlistData(
            label: "com.fengli.bnpaste",
            executablePath: executablePath
        )
        let decoded = try PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
        )
        let dictionary = try XCTUnwrap(decoded as? [String: Any])
        XCTAssertEqual(dictionary["Label"] as? String, "com.fengli.bnpaste")
        XCTAssertEqual(dictionary["ProgramArguments"] as? [String], [executablePath])
        XCTAssertEqual(dictionary["RunAtLoad"] as? Bool, true)
        XCTAssertEqual(dictionary["KeepAlive"] as? Bool, false)
        XCTAssertEqual(dictionary["LimitLoadToSessionType"] as? String, "Aqua")
        XCTAssertEqual(dictionary["ProcessType"] as? String, "Interactive")
    }
}
