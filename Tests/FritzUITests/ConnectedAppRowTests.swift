import FritzModelCore
import FritzUI
import SwiftUI
import XCTest

@MainActor final class ConnectedAppRowTests: XCTestCase {
    func testConnectionFeedbackKeepsSwitchRowHeight() {
        for scheme in [ColorScheme.light, .dark] {
            for width: CGFloat in [460, 600] {
                func height(_ issue: ConnectedAppIssue?) -> CGFloat {
                    let row = ConnectedAppRow("Contacts", appName: "Example", isOn: .constant(false), issue: issue)
                        .toggleStyle(.switch)
                        .environment(\.colorScheme, scheme)
                        .frame(width: width)
                    return NSHostingView(rootView: row).fittingSize.height
                }
                let normal = height(nil)
                XCTAssertGreaterThan(normal, 0)
                XCTAssertEqual(height(.denied("Contacts")), normal)
                XCTAssertEqual(height(.failure("Could not save.\nCheck permissions and try again.")), normal)
            }
        }
    }
}
