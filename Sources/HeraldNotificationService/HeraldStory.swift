import Foundation
import UserNotifications

/// One page of a Herald push story.
public struct HeraldStoryPage: Equatable, Sendable {
    public let imageURL: URL
    public let title: String
    public let subtitle: String
    public let deeplink: URL?
}

/// Push stories: a Herald push with 2 to 10 pages (`herald_story`, `aps.category` `HERALD_STORY`). The service
/// extension downloads every page's image; the `HeraldPushStory` content extension shows the pages.
public enum HeraldStory {
    /// The payload key with the pages: `[{"image_url","title","subtitle","deeplink"?}]`, a JSON array or a JSON string.
    public static let pagesKey = "herald_story"
    /// The `aps.category` Herald's sender sets on a story; the content extension's `UNNotificationExtensionCategory`.
    public static let category = "HERALD_STORY"
    /// The action that opens a page is `herald_story_page_<index>` (from 0); the app logs it as a button tap with that id.
    public static let pageActionPrefix = "herald_story_page_"
    /// The identifier of page `index`'s image attachment.
    public static func attachmentId(_ index: Int) -> String { "herald-story-\(index)" }

    /// The pages of a story push: invalid pages (no https image, empty title or subtitle) dropped, then at most 10
    /// kept; empty unless at least 2 remain. HeraldSDK and Android's herald-fcm use the same rules, so page indices match.
    public static func pages(in userInfo: [AnyHashable: Any]) -> [HeraldStoryPage] {
        var raw = userInfo[pagesKey]
        if let text = raw as? String, let data = text.data(using: .utf8) {
            raw = try? JSONSerialization.jsonObject(with: data)
        }
        guard let items = raw as? [Any] else { return [] }
        let pages = items.compactMap { item -> HeraldStoryPage? in
            guard let object = item as? [String: Any], let image = object["image_url"] as? String,
                let url = URL(string: image), url.scheme?.lowercased() == "https",
                let title = object["title"] as? String, !title.isEmpty,
                let subtitle = object["subtitle"] as? String, !subtitle.isEmpty
            else { return nil }
            let link = (object["deeplink"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
            return HeraldStoryPage(imageURL: url, title: title, subtitle: subtitle, deeplink: link)
        }.prefix(10)
        return pages.count >= 2 ? Array(pages) : []
    }

    /// The category before the content extension sets its own buttons: one "Open" for the first page, so a device
    /// without the content extension still gets a working button.
    static func notificationCategory(openTitle: String) -> UNNotificationCategory {
        let open = UNNotificationAction(identifier: "\(pageActionPrefix)0", title: openTitle, options: [.foreground])
        return UNNotificationCategory(identifier: category, actions: [open], intentIdentifiers: [], options: [.customDismissAction])
    }

    /// The category set with Herald's story category added; nil when one is already registered.
    static func categories(adding story: UNNotificationCategory, to existing: Set<UNNotificationCategory>) -> Set<UNNotificationCategory>? {
        existing.contains { $0.identifier == category } ? nil : existing.union([story])
    }

    /// Registers the story category if the app hasn't, so the system shows the content extension.
    static func registerCategory(openTitle: String) async {
        let center = UNUserNotificationCenter.current()
        guard let updated = categories(adding: notificationCategory(openTitle: openTitle), to: await center.notificationCategories())
        else { return }
        center.setNotificationCategories(updated)
        // Read back so the registration has landed before the notification is shown.
        _ = await center.notificationCategories()
    }

    /// Attaches every page's image (attachment ids from `attachmentId`, in page order), downloaded in parallel
    /// within `timeout`. Pages whose image fails are left out; the content extension downloads those itself.
    public static func attachImages(
        to content: UNNotificationContent, pages: [HeraldStoryPage], timeout: TimeInterval,
        session: URLSession = .shared
    ) async -> UNNotificationContent {
        // UNNotificationAttachment is immutable but not marked Sendable.
        struct Downloaded: @unchecked Sendable {
            let index: Int
            let attachment: UNNotificationAttachment?
        }
        let attachments = await withTaskGroup(of: Downloaded.self) { group in
            for (index, page) in pages.enumerated() {
                group.addTask {
                    let attachment = await HeraldRichPush.downloadAttachment(
                        from: page.imageURL, timeout: timeout, session: session, identifier: attachmentId(index)
                    )
                    return Downloaded(index: index, attachment: attachment)
                }
            }
            var found: [Downloaded] = []
            for await item in group { found.append(item) }
            return found.sorted { $0.index < $1.index }.compactMap(\.attachment)
        }
        guard !attachments.isEmpty, let mutable = content.mutableCopy() as? UNMutableNotificationContent else { return content }
        mutable.attachments = attachments
        return mutable
    }
}
