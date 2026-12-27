@testable import FritzChatUI
import Observation
import SwiftUI
import Synchronization
import XCTest

@MainActor final class ChatTranscriptTests: XCTestCase {
    func testStableLayoutDoesNotInvalidateConversation() {
        let transcript = ChatTranscript(idType: UUID.self)
        let short = ChatScrollState.Geometry(contentHeight: 380, viewportHeight: 700, visibleBottom: 700)
        transcript.updateGeometry(short, hasNewer: false)
        let changed = Mutex(false)
        withObservationTracking {
            _ = transcript.scroll.followsLatest
            _ = transcript.viewportHeight
            _ = transcript.position
        } onChange: {
            changed.withLock { $0 = true }
        }
        transcript.updateGeometry(short, hasNewer: false)
        transcript.followLatest()
        XCTAssertFalse(changed.withLock { $0 })
    }

    func testPageRestorationKeepsReadingPositionUntilLatestIsVisible() {
        let transcript = ChatTranscript(idType: Int64.self)
        let anchor: Int64 = 42
        transcript.scroll = ChatScrollState(followsLatest: false)
        transcript.position.scrollTo(id: anchor, anchor: .top)
        let page = ChatScrollState.Geometry(contentHeight: 1_400, viewportHeight: 600, visibleBottom: 1_400)
        transcript.updateGeometry(page, hasNewer: true)
        transcript.followLatest()
        XCTAssertEqual(transcript.position.viewID(type: Int64.self), anchor)
        XCTAssertEqual(transcript.viewportHeight, 600)
        XCTAssertFalse(transcript.scroll.followsLatest)
        transcript.updateGeometry(page, hasNewer: false)
        transcript.followLatest()
        XCTAssertTrue(transcript.scroll.followsLatest)
        XCTAssertEqual(transcript.position.edge, .bottom)
    }
}
