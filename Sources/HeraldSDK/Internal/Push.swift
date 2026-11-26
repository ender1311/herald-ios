import Foundation
#if os(iOS)
import UIKit
#endif
#if os(iOS) && canImport(ActivityKit)
import ActivityKit
import HeraldLiveActivity
#endif

enum PushToken {
    /// APNs device token as lowercase hex, the form APNs and Herald expect.
    static func hex(_ token: Data) -> String {
        token.map { String(format: "%02x", $0) }.joined()
    }
}

enum LiveActivityTokens {
    /// Forwards each Live Activity push-to-start token as hex. iOS 18+ only: Herald updates and ends
    /// activities over broadcast channels, which need iOS 18.
    static func observe(_ forward: @escaping @Sendable (String) -> Void) {
        #if os(iOS) && canImport(ActivityKit)
        guard #available(iOS 18.0, *) else { return }
        Task {
            for await token in Activity<HeraldActivityAttributes>.pushToStartTokenUpdates {
                forward(PushToken.hex(token))
            }
        }
        #endif
    }
}

enum PushRegistrar {
    /// Registers with APNs; iOS hands the token to the app's `didRegisterForRemoteNotifications…`.
    @Sendable static func register() async {
        #if os(iOS)
        await MainActor.run { UIApplication.shared.registerForRemoteNotifications() }
        #endif
    }
}

enum PushEnvironment {
    /// "sandbox" for simulator and development-signed builds, "production" otherwise (App Store and
    /// TestFlight builds carry no embedded provisioning profile).
    static let current: String = detect()

    private static func detect() -> String {
        #if targetEnvironment(simulator)
        return "sandbox"
        #else
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
            let data = try? Data(contentsOf: url),
            let text = String(data: data, encoding: .isoLatin1)
        else { return "production" }
        return apsEnvironment(inProfile: text) == "development" ? "sandbox" : "production"
        #endif
    }

    /// The `aps-environment` entitlement from the plist embedded in a provisioning profile.
    static func apsEnvironment(inProfile text: String) -> String? {
        guard let key = text.range(of: "<key>aps-environment</key>") else { return nil }
        let rest = text[key.upperBound...]
        guard let open = rest.range(of: "<string>"), let close = rest.range(of: "</string>", range: open.upperBound..<rest.endIndex)
        else { return nil }
        return rest[open.upperBound..<close.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Fields Herald reads from an APNs payload. Sent today by src/lib/esp/providers/apns.ts:
/// `nexus_decision_id`, `deeplink` (and `image_url`, read by HeraldNotificationService). Optional keys the
/// Android SDK also reads, for senders that add them: `herald_message_id` and `herald_actions` (up to 3
/// buttons, `[{"id","title","deeplink"?}]`, as a JSON array or a JSON string).
struct HeraldPushPayload: Equatable {
    static let decisionKey = "nexus_decision_id"  // legacy key, kept by the server for compatibility
    static let messageKey = "herald_message_id"
    static let actionsKey = "herald_actions"
    static let maxActions = 3
    static let storyKey = "herald_story"
    static let storyPagePrefix = "herald_story_page_"

    struct Action: Equatable {
        let id: String
        let title: String
        let deeplink: URL?
    }

    let decisionId: String?
    let messageId: String?
    let deeplink: URL?
    let actions: [Action]
    /// A push story's page links, by page as `HeraldStory.pages(in:)` keeps them (https image, non-empty title and
    /// subtitle, at most 10, none unless 2 remain); a page without a link opens the app with no deep link.
    let storyLinks: [URL?]

    /// Nil when the push is not from Herald (neither a decision id nor a message id), or is a sync push.
    init?(userInfo: [AnyHashable: Any]) {
        guard userInfo[Herald.syncKey] as? String != "1" else { return nil }
        decisionId = Self.nonEmpty(userInfo[Self.decisionKey])
        messageId = Self.nonEmpty(userInfo[Self.messageKey])
        guard decisionId != nil || messageId != nil else { return nil }
        deeplink = Self.nonEmpty(userInfo["deeplink"]).flatMap(URL.init(string:))
        actions = Self.actions(userInfo[Self.actionsKey])
        storyLinks = Self.storyLinks(userInfo[Self.storyKey])
    }

    /// The id interactions are logged under: the message id, else the decision id.
    var interactionId: String { messageId ?? decisionId ?? "" }

    /// The deep link for a tap: the button's own link when it has one (or the story page's, for the content
    /// extension's `herald_story_page_<index>`), else the push's.
    func deeplink(forAction identifier: String?) -> URL? {
        if let identifier, identifier.hasPrefix(Self.storyPagePrefix),
            let page = Int(identifier.dropFirst(Self.storyPagePrefix.count)), storyLinks.indices.contains(page)
        {
            return storyLinks[page]
        }
        return actions.first { $0.id == identifier }?.deeplink ?? deeplink
    }

    private static func nonEmpty(_ value: Any?) -> String? {
        guard let text = value as? String, !text.isEmpty else { return nil }
        return text
    }

    /// A JSON array of objects, or a JSON string of one; non-objects become empty.
    private static func objects(_ value: Any?) -> [[String: Any]] {
        var raw = value
        if let text = value as? String, let data = text.data(using: .utf8) {
            raw = try? JSONSerialization.jsonObject(with: data)
        }
        return (raw as? [Any] ?? []).map { $0 as? [String: Any] ?? [:] }
    }

    /// The same page rules as `HeraldStory.pages(in:)` in HeraldNotificationService (and Android's `parseStory`),
    /// so a page index from the content extension points at the same page here.
    static func storyLinks(_ value: Any?) -> [URL?] {
        let links = objects(value).compactMap { page -> URL?? in
            guard let image = nonEmpty(page["image_url"]).flatMap(URL.init(string:)), image.scheme?.lowercased() == "https",
                nonEmpty(page["title"]) != nil, nonEmpty(page["subtitle"]) != nil
            else { return nil }
            return .some(nonEmpty(page["deeplink"]).flatMap(URL.init(string:)))
        }.prefix(10)
        return links.count >= 2 ? Array(links) : []
    }

    /// Malformed entries are skipped; at most `maxActions` are kept.
    static func actions(_ value: Any?) -> [Action] {
        let parsed = objects(value).compactMap { object -> Action? in
            guard let id = nonEmpty(object["id"]), let title = nonEmpty(object["title"])
            else { return nil }
            return Action(id: id, title: title, deeplink: nonEmpty(object["deeplink"]).flatMap(URL.init(string:)))
        }
        return Array(parsed.prefix(maxActions))
    }
}
