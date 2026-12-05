import XCTest
@testable import HeraldSDK

/// Onboarding screens and tooltips: the `screens` and `tooltip` message types.
final class OnboardingScreensTests: XCTestCase {
    private func payload(_ type: String, _ extra: String) -> Data {
        Data("""
        {"data":{"inAppMessages":[{"id":"m1","type":"\(type)","trigger":{"type":"session_start"},"reEligibility":{"mode":"once"},
        "content":{"header":"Log it","body":"Tap here","imageUrl":null,"buttons":[],"html":null,"slideFrom":null,"dismissAfterSeconds":null,
        \(extra)}}]}}
        """.utf8)
    }

    func testDecodesScreens() throws {
        let json = #"""
        "screens":{"id":"camp1","skippable":true,"pages":[
        {"imageUrl":"https://cdn.example.com/a.png","title":"Welcome","body":null,"buttons":[{"id":"page_1_button_1","text":"Next","action":{"type":"next","value":null}}]},
        {"imageUrl":null,"title":"Plans","body":"Pick one","buttons":[{"id":"page_2_button_1","text":"Allow","action":{"type":"push_permission","value":null}},
        {"id":"page_2_button_2","text":"See plans","action":{"type":"deeplink","value":"myapp://plans"}}]}]}
        """#
        let message = try XCTUnwrap(MessagesPayload.decode(payload("screens", json)).inAppMessages.first)
        XCTAssertEqual(message.type, .screens)
        let screens = try XCTUnwrap(message.content.screens)
        XCTAssertEqual(screens.id, "camp1")
        XCTAssertTrue(screens.skippable)
        XCTAssertEqual(screens.pages.map(\.title), ["Welcome", "Plans"])
        XCTAssertEqual(screens.pages[0].imageUrl, URL(string: "https://cdn.example.com/a.png"))
        XCTAssertEqual(screens.pages[1].buttons.map(\.action), [.pushPermission, .deeplink])
        XCTAssertEqual(screens.pages[1].buttons[1].url, URL(string: "myapp://plans"))
    }

    func testDropsScreensAndTooltipsItCannotShow() throws {
        for bad in [
            #""screens":{"id":"c","pages":[]}"#,
            #""screens":{"id":"c","pages":[{"title":"T","buttons":[{"id":"b","text":"Go","action":{"type":"jump","value":null}}]}]}"#,
            #""screens":{"id":"c","pages":[{"title":"T","buttons":[{"id":"b","text":"Go","action":{"type":"deeplink","value":null}}]}]}"#,
            #""screens":null"#,
        ] {
            XCTAssertTrue(try MessagesPayload.decode(payload("screens", bad)).inAppMessages.isEmpty, bad)
        }
        XCTAssertTrue(try MessagesPayload.decode(payload("tooltip", #""tooltip":{"anchor":""}"#)).inAppMessages.isEmpty)
    }

    func testDecodesATooltip() throws {
        let message = try XCTUnwrap(MessagesPayload.decode(payload("tooltip", #""tooltip":{"anchor":"log-workout"}"#)).inAppMessages.first)
        XCTAssertEqual(message.type, .tooltip)
        XCTAssertEqual(message.content.tooltipAnchor, "log-workout")
        XCTAssertEqual(message.content.header, "Log it")
    }
}

/// A tooltip waiting for its anchor never holds up other in-app messages.
final class WaitingTooltipTests: XCTestCase {
    private let messages = Data(#"""
    {"data":{"syncedAt":"2026-12-05T00:00:00.000Z","contentCards":[],"inAppMessages":[
    {"id":"tip","type":"tooltip","priority":5,"trigger":{"type":"event","event":"home_opened"},"reEligibility":{"mode":"once"},
     "content":{"header":"Log it","body":null,"imageUrl":null,"buttons":[],"tooltip":{"anchor":"log-workout"}}},
    {"id":"modal","type":"modal","priority":1,"trigger":{"type":"event","event":"workout_completed"},"reEligibility":{"mode":"once"},
     "content":{"header":"Nice work","body":null,"imageUrl":null,"buttons":[]}}]}}
    """#.utf8)

    private func waitUntil(_ condition: () async -> Bool) async {
        for _ in 0..<2000 where !(await condition()) { await Task.yield() }
    }

    func testAWaitingTooltipDoesNotStopAModalAndShowsWhenItsAnchorArrives() async throws {
        let harness = CoreHarness()
        let core = harness.makeCore()
        await core.appDidBecomeActive()
        await core.drain()
        harness.transport.enqueueMessages(FakeResponse(status: 200, headers: [:], body: messages))
        await core.syncMessages()
        harness.output.setRefused(["tip"])

        await core.track("home_opened", properties: [:])
        await core.drain()
        XCTAssertEqual(harness.output.offered.map(\.id), ["tip"])
        let waiting = await core.waitingTooltipIds
        XCTAssertEqual(waiting, ["tip"])

        // The higher-priority tooltip is still pending but skipped: the modal shows.
        harness.clock.advance(60)
        await core.track("workout_completed", properties: [:])
        await core.drain()
        XCTAssertEqual(harness.output.offered.map(\.id), ["tip", "modal"])
        await harness.output.closeAll()
        await waitUntil { await core.showingId == nil }
        await core.drain()
        XCTAssertEqual(harness.output.offered.map(\.id), ["tip", "modal"], "closing the modal doesn't re-offer the waiting tooltip")

        // registerAnchor calls showNext(): the tooltip is offered again and shows.
        harness.output.setRefused([])
        await core.showNext()
        await core.drain()
        await waitUntil { harness.output.offered.count == 3 }
        XCTAssertEqual(harness.output.offered.map(\.id), ["tip", "modal", "tip"])
        let pending = await core.state.pendingMessageIds
        XCTAssertEqual(pending, [])
    }
}
