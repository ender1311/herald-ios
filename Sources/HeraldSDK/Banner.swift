import Combine
import Foundation

/// The banner Herald picked for this person in one of the app's placements (Settings › Placements in the console).
/// Show it with `HeraldUI`'s `BannerView(placement:)`, or in your own UI from `Herald.shared.banner(for:)`; custom
/// UIs report what happened with `Herald.shared.logImpression(_:)` and `logClick(_:)`.
public struct Banner: Sendable, Hashable, Identifiable {
    public let id: String
    /// The placement key the app asks for, such as `home_top`.
    public let placement: String
    public let title: String?
    public let body: String?
    public let imageUrl: URL?
    /// The button text, when the banner has one.
    public let cta: String?
    /// Deep link or web URL opened on click.
    public let url: URL?
    public let expiresAt: Date?
    /// Herald decision this banner came from; sent back with interactions so the outcome is attributed.
    public let decisionId: String?

    public init(
        id: String, placement: String, title: String? = nil, body: String? = nil, imageUrl: URL? = nil, cta: String? = nil,
        url: URL? = nil, expiresAt: Date? = nil, decisionId: String? = nil
    ) {
        self.id = id
        self.placement = placement
        self.title = title
        self.body = body
        self.imageUrl = imageUrl
        self.cta = cta
        self.url = url
        self.expiresAt = expiresAt
        self.decisionId = decisionId
    }

    func isExpired(at now: Date) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt <= now
    }
}

extension Banner: Decodable {
    private enum CodingKeys: String, CodingKey { case id, placement, title, body, imageUrl, cta, url, expiresAt, decisionId }

    /// Lenient decoding: `id` and `placement` are required, every other field falls back to nil.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(String.self, forKey: .id),
            placement: try c.decode(String.self, forKey: .placement),
            title: c.lenient(String.self, .title),
            body: c.lenient(String.self, .body),
            imageUrl: c.lenientURL(.imageUrl),
            cta: c.lenient(String.self, .cta),
            url: c.lenientURL(.url),
            expiresAt: c.lenientDate(.expiresAt),
            decisionId: c.lenient(String.self, .decisionId)
        )
    }
}

/// The current user's banners, one per placement, unexpired. Observe it from SwiftUI
/// (`@ObservedObject var store = Herald.shared.banners`) or read `banner(for:)`.
@MainActor
public final class BannerStore: ObservableObject {
    @Published public private(set) var banners: [Banner] = []

    nonisolated init() {}

    /// The banner for `placement`, or nil when Herald has none for this person (or it expired).
    public func banner(for placement: String) -> Banner? {
        banners.first { $0.placement == placement && !$0.isExpired(at: Date()) }
    }

    func update(_ banners: [Banner]) {
        guard banners != self.banners else { return }
        self.banners = banners
    }
}
