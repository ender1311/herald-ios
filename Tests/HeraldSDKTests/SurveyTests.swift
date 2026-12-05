import XCTest
@testable import HeraldSDK

/// In-app surveys: the `survey` message type and `logSurveyAnswer`'s event and attributes.
final class SurveyTests: XCTestCase {
    private func payload(_ survey: String) -> Data {
        Data("""
        {"data":{"inAppMessages":[{"id":"m1","type":"survey","trigger":{"type":"session_start"},"reEligibility":{"mode":"once"},
        "content":{"header":null,"body":null,"imageUrl":null,"buttons":[],"html":null,"slideFrom":null,"dismissAfterSeconds":null,
        "survey":\(survey)}}]}}
        """.utf8)
    }

    func testDecodesASurvey() throws {
        let json = #"""
        {"id":"camp1","key":"member_pulse","questions":[{"key":"nps","type":"nps","prompt":"Recommend us?"},
        {"key":"why","type":"multiple_choice","prompt":"Why?","choices":["Classes","Pool"]}],"thankYou":{"title":"Thanks!","body":null}}
        """#
        let message = try XCTUnwrap(MessagesPayload.decode(payload(json)).inAppMessages.first)
        XCTAssertEqual(message.type, .survey)
        let survey = try XCTUnwrap(message.content.survey)
        XCTAssertEqual(survey.id, "camp1")
        XCTAssertEqual(survey.questions.map(\.type), [.nps, .multipleChoice])
        XCTAssertEqual(survey.questions[1].choices, ["Classes", "Pool"])
        XCTAssertEqual(survey.thankYou, InAppSurvey.ThankYou(title: "Thanks!"))
    }

    func testDropsASurveyItCannotShow() throws {
        for bad in [
            #"{"id":"c","key":"k","questions":[{"key":"q","type":"slider","prompt":"?"}]}"#,
            #"{"id":"c","key":"k","questions":[{"key":"q","type":"single_choice","prompt":"?","choices":["one"]}]}"#,
            #"{"id":"c","key":"k","questions":[]}"#,
            "null",
        ] {
            XCTAssertTrue(try MessagesPayload.decode(payload(bad)).inAppMessages.isEmpty, bad)
        }
    }

    @MainActor
    func testAnswersSendAnEventAndSetAttributes() async throws {
        let transport = FakeTransport()
        transport.enqueueMessages(FakeResponse(status: 200, body: try fixtureData("messages-empty")))
        let herald = Herald()
        var configuration = HeraldConfiguration(appKey: "pk_live", endpoint: URL(string: "https://h.example.com")!)
        configuration.flushInterval = 3600
        configuration.trackLifecycleEvents = false
        herald.start(configuration, storage: { Storage(directory: tempDirectory()) }, transport: transport, deviceInfo: FixtureDeviceInfo())
        let survey = InAppSurvey(id: "camp1", key: "member_pulse", questions: [
            .init(key: "nps", type: .nps, prompt: "Recommend us?"), .init(key: "why", type: .multipleChoice, prompt: "Why?", choices: ["A", "B"]),
        ])
        let message = InAppMessage(id: "m1", type: .survey, content: .init(survey: survey))
        herald.logSurveyAnswer(message, questionId: "nps", answer: .number(9))
        herald.logSurveyAnswer(message, questionId: "why", answer: .array(["A", "B"]))
        herald.flush()
        for _ in 0..<200 where transport.batchRequests.isEmpty {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let events = try transport.batchBodies().flatMap { $0.objectValue?["events"]?.arrayValue ?? [] }.compactMap(\.objectValue)
        let answers = events.filter { $0["name"] == "survey_answered" }.map { $0["properties"] ?? .null }
        XCTAssertEqual(answers, [
            ["surveyId": "camp1", "questionId": "nps", "answer": 9],
            ["surveyId": "camp1", "questionId": "why", "answer": ["A", "B"]],
        ])
        let attributes = events.filter { $0["type"] == "attributes" }.map { $0["attributes"] ?? .null }
        XCTAssertEqual(attributes, [
            ["survey.member_pulse.nps": 9, "nps_score": 9],
            ["survey.member_pulse.why": ["A", "B"]],
        ])
    }
}
