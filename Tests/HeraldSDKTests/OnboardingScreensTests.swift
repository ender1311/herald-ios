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
