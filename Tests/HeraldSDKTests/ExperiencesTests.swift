import XCTest
@testable import HeraldSDK

/// Experiences from the messages sync (`messages-experiences.json`), offline cache, and `experience_viewed` once per
/// session. Android's ExperiencesTest asserts the same.
final class ExperiencesTests: XCTestCase {
    private func viewedEvents(_ harness: CoreHarness) throws -> [[String: HeraldValue]] {
        let events = try XCTUnwrap(harness.transport.batchBodies().first?.objectValue?["events"]?.arrayValue)
        return events.compactMap(\.objectValue).filter { $0["name"] == "experience_viewed" }
    }

    func testDecodesValidEntriesAndSkipsMalformedOnes() throws {
        let payload = try MessagesPayload.decode(fixtureData("messages-experiences"))
        XCTAssertEqual(payload.experiences?.keys.sorted(), ["onboarding_flow", "paywall_layout"])
        XCTAssertEqual(payload.experiences?["onboarding_flow"], ExperienceVariant(
            variant: "B", value: ["steps": 1, "skippable": true, "title": "Welcome"]))
        XCTAssertEqual(payload.experiences?["paywall_layout"]?.value, [:])
        // A body without experiences (an older server, the TypeScript route) has none to apply.
        XCTAssertNil(try MessagesPayload.decode(fixtureData("messages")).experiences)
    }

    func testNilBeforeSyncThenCachedForOfflineAndClearedOnReset() async throws {
        let harness = CoreHarness()
        let core = harness.makeCore()
        XCTAssertNil(core.experiencesMirror.withLock { $0["onboarding_flow"] })
        harness.transport.enqueueMessages(FakeResponse(status: 200, body: try fixtureData("messages-experiences")))
        await core.syncMessages()
        XCTAssertEqual(core.experiencesMirror.withLock { $0["onboarding_flow"]?.variant }, "B")

        // Offline relaunch: the cached sync applies before any network.
        let relaunched = harness.makeCore()
        XCTAssertEqual(relaunched.experiencesMirror.withLock { $0["onboarding_flow"]?.value["steps"] }, 1)

        await relaunched.reset()
        XCTAssertEqual(relaunched.experiencesMirror.withLock { $0 }, [:])
    }

    func testABodyWithoutExperiencesKeepsTheCachedValuesAndAnExplicitMapReplacesThem() async throws {
        let harness = CoreHarness()
        let core = harness.makeCore()
        harness.transport.enqueueMessages(FakeResponse(status: 200, body: try fixtureData("messages-experiences")))
        await core.syncMessages()
        harness.transport.enqueueMessages(FakeResponse(status: 200, body: try fixtureData("messages")))
        await core.syncMessages()
        XCTAssertEqual(core.experiencesMirror.withLock { $0["onboarding_flow"]?.variant }, "B")
        // Kept across a relaunch too, though the cached body no longer has them.
        XCTAssertEqual(harness.makeCore().experiencesMirror.withLock { $0["onboarding_flow"]?.variant }, "B")

        let empty = #"{"data":{"syncedAt":null,"contentCards":[],"inAppMessages":[],"experiences":{}}}"#
        harness.transport.enqueueMessages(FakeResponse(status: 200, body: Data(empty.utf8)))
        await core.syncMessages()
        XCTAssertEqual(core.experiencesMirror.withLock { $0 }, [:])
    }

    func testViewedOncePerSessionPerKey() async throws {
        let harness = CoreHarness()
        let core = harness.makeCore()
        await core.experienceViewed(key: "onboarding_flow", variant: "B")
        await core.experienceViewed(key: "onboarding_flow", variant: "B")
        await core.experienceViewed(key: "paywall_layout", variant: "A")
        await core.endSessionForTesting()
        harness.clock.advance(1)  // a new session id
        await core.experienceViewed(key: "onboarding_flow", variant: "B")
        await core.drain()
        await core.flushNow()
        let viewed = try viewedEvents(harness)
        XCTAssertEqual(viewed.map { $0["properties"] }, [
            ["key": "onboarding_flow", "variant": "B"],
            ["key": "paywall_layout", "variant": "A"],
            ["key": "onboarding_flow", "variant": "B"],
        ])
        XCTAssertEqual(viewed.map { $0["type"] }, [.string("track"), .string("track"), .string("track")])
    }
}
