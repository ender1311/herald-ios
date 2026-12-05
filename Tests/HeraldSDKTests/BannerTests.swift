import XCTest
@testable import HeraldSDK

/// Banners (SDK 0.7.0): decoding, publishing, interactions and the 30-minute refresh. Same cases as Android's BannerTest.
final class BannerTests: XCTestCase {
    private func interactions(_ harness: CoreHarness) throws -> [[String: HeraldValue]] {
        try harness.transport.batchBodies()
            .flatMap { $0.objectValue?["events"]?.arrayValue ?? [] }.compactMap(\.objectValue)
            .filter { $0["type"] == .string("interaction") }
    }

    func testDecodesBannersAndSkipsOneWithoutAPlacement() throws {
        let payload = try MessagesPayload.decode(fixtureData("messages"))
        XCTAssertEqual(payload.banners.map(\.id), ["msg_b1", "msg_b2"])
        let first = try XCTUnwrap(payload.banners.first)
        XCTAssertEqual(first.placement, "home_top")
        XCTAssertEqual(first.title, "Spring sale")
        XCTAssertEqual(first.cta, "Shop")
        XCTAssertEqual(first.url, URL(string: "lumen://plus"))
        XCTAssertEqual(first.decisionId, "dec_3")
        XCTAssertNil(payload.banners[1].title)
        XCTAssertEqual(payload.banners[1].expiresAt, WireDate.parse("2026-12-01T00:00:00.000Z"))
    }

    func testAResponseWithoutBannersHasNone() throws {
        let payload = try MessagesPayload.decode(fixtureData("messages-empty"))
        XCTAssertEqual(payload.banners, [])
    }

    func testPublishesUnexpiredBannersAndNoneWhileDisabled() async throws {
        let harness = CoreHarness()
        let core = harness.makeCore()
        await core.debugApply(try MessagesPayload.decode(fixtureData("messages")))
        await core.drain()
        XCTAssertEqual(harness.output.lastBanners?.map(\.id), ["msg_b1", "msg_b2"])
        harness.clock.set(WireDate.parse("2026-12-02T00:00:00.000Z")!)
        await core.setEnabled(true)  // any publish re-filters
        await core.drain()
        XCTAssertEqual(harness.output.lastBanners?.map(\.id), ["msg_b1"], "msg_b2 expired")
        await core.setEnabled(false)
        await core.drain()
        XCTAssertEqual(harness.output.lastBanners, [])
    }

    func testImpressionOncePerSessionAndEveryClick() async throws {
        let harness = CoreHarness()
        let core = harness.makeCore()
        await core.debugApply(try MessagesPayload.decode(fixtureData("messages")))
        let visible = await core.visibleBanners()
        let banner = try XCTUnwrap(visible.first)
        await core.logBannerImpression(banner)
        await core.logBannerImpression(banner)
        await core.logBannerClick(banner)
        await core.logBannerClick(banner)
        await core.flushNow()
        let sent = try interactions(harness)
        XCTAssertEqual(sent.map { $0["action"]?.stringValue }, ["impression", "click", "click"])
        for event in sent {
            XCTAssertEqual(event["kind"], "banner")
            XCTAssertEqual(event["messageId"], "msg_b1")
            XCTAssertEqual(event["decisionId"], "dec_3")
        }
    }

    func testARejectedImpressionIsNotRememberedAsSeen() async throws {
        let harness = CoreHarness()
        let core = harness.makeCore()
        let bad = Banner(id: "b_bad", placement: "home_top", title: "T", decisionId: String(repeating: "d", count: 201))
        await core.logBannerImpression(bad)
        await core.flushNow()
        XCTAssertEqual(try interactions(harness).count, 0)
        let seen = await core.state.impressedCardIds
        XCTAssertFalse(seen.contains("b_bad"))
    }

    func testSyncsAgainAfterThirtyMinutesInTheForeground() async throws {
        let harness = CoreHarness()
        let core = harness.makeCore()
        await core.syncMessages()
        XCTAssertEqual(harness.transport.messageRequests.count, 1)
        harness.clock.advance(29 * 60)
        await core.syncIfStale()
        await core.drain()
        XCTAssertEqual(harness.transport.messageRequests.count, 1)
        harness.clock.advance(60)
        await core.syncIfStale()
        await core.drain()
        XCTAssertEqual(harness.transport.messageRequests.count, 2)
    }
}
