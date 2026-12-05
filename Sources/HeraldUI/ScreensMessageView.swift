#if os(iOS)
import HeraldSDK
import SwiftUI
import UserNotifications

/// Onboarding screens: full-screen pages swiped in order, with progress dots and an optional Skip. Sends
/// `screens_viewed` (`messageId`, `page`, 1-based) the first time each page shows, `screens_button_tapped`
/// (+ `buttonId`) for every button, and `screens_completed` when a button on the last page ends the flow. Skip, and
/// Close on an earlier page, end it without completing.
public struct ScreensMessageView: View {
    let message: InAppMessage
    let actions: InAppMessageActions
    @Environment(\.heraldTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @State private var page = 0
    @State private var viewed: Set<Int> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(message: InAppMessage, actions: InAppMessageActions) {
        self.message = message
        self.actions = actions
    }

    private var screens: InAppScreens { message.content.screens ?? InAppScreens(id: "", pages: []) }

    public var body: some View {
        let colors = MessageColors(style: message.style, theme: theme, colorScheme: colorScheme)
        let pages = screens.pages
        ZStack(alignment: .topTrailing) {
            colors.background.ignoresSafeArea()
            VStack(spacing: theme.spacing) {
                TabView(selection: $page) {
                    ForEach(pages.indices, id: \.self) { i in
                        pageView(pages[i], index: i, colors: colors).tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                if pages.count > 1 {
                    HStack(spacing: 8) {
                        ForEach(pages.indices, id: \.self) { i in
                            Circle().fill(colors.text.opacity(i == page ? 1 : 0.25)).frame(width: 8, height: 8)
                        }
                    }
                    .padding(.bottom, theme.spacing)
                    .accessibilityHidden(true)
                }
            }
            if screens.skippable {
                Button { actions.dismiss() } label: {
                    Text(ScreensStrings.skip)
                        .font(theme.typography.button)
                        .foregroundStyle(colors.text)
                        .frame(minWidth: 44, minHeight: 44)
                        .padding(.horizontal, theme.spacing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .onAppear { logView(page) }
        .onChange(of: page) { new in
            logView(new)
            UIAccessibility.post(notification: .screenChanged, argument: nil)
        }
    }

    private func pageView(_ p: InAppScreens.Page, index: Int, colors: MessageColors) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing) {
                if let url = p.imageUrl { HeraldImage(url: url, aspectRatio: 4 / 3) }
                VStack(alignment: .leading, spacing: 6) {
                    Text(p.title).font(theme.typography.title).accessibilityAddTraits(.isHeader)
                    if let body = p.body { Text(body).font(theme.typography.body) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, theme.spacing * 1.5)
                .accessibilityElement(children: .combine)
                .accessibilityHint(screens.pages.count > 1 ? Text(ScreensStrings.progress(index + 1, screens.pages.count)) : Text(""))
                VStack(spacing: 8) {
                    ForEach(Array(p.buttons.enumerated()), id: \.element.id) { k, button in
                        Button { tap(button, page: index) } label: {
                            Text(button.text)
                                .font(theme.typography.button)
                                .foregroundStyle(k == 0 ? colors.buttonText : colors.text)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(k == 0 ? colors.button : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: colors.cornerRadius, style: .continuous))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, theme.spacing * 1.5)
            }
            .padding(.top, p.imageUrl == nil ? 56 : 0)
        }
        .foregroundStyle(colors.text)
    }

    private func logView(_ index: Int) {
        guard viewed.insert(index).inserted else { return }
        Herald.shared.track("screens_viewed", properties: ["messageId": .string(screens.id), "page": .number(Double(index + 1))])
    }

    private func tap(_ button: InAppScreens.Button, page index: Int) {
        Herald.shared.track("screens_button_tapped", properties: [
            "messageId": .string(screens.id), "page": .number(Double(index + 1)), "buttonId": .string(button.id),
        ])
        actions.clicked(buttonId: button.id)
        let last = index == screens.pages.count - 1
        switch button.action {
        case .next: advance(from: index)
        case .close: finish(completed: last)
        case .deeplink:
            if let url = button.url { Herald.shared.openDeepLink(url) }
            finish(completed: last)
        case .pushPermission:
            Task { @MainActor in
                // Once denied, iOS never prompts again: the app's notification settings are the only way back.
                if await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied,
                    let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                    await UIApplication.shared.open(url)
                } else {
                    _ = await Herald.shared.requestPushAuthorization()
                }
                advance(from: index)
            }
        }
    }

    private func advance(from index: Int) {
        if index == screens.pages.count - 1 {
            finish(completed: true)
        } else {
            withAnimation(reduceMotion ? nil : .default) { page = index + 1 }
        }
    }

    private func finish(completed: Bool) {
        if completed { Herald.shared.track("screens_completed", properties: ["messageId": .string(screens.id)]) }
        actions.dismiss()
    }
}

/// Onboarding screens' and tooltips' fixed copy; translate it with these keys in the app's Localizable.strings.
enum ScreensStrings {
    static var skip: String { SurveyStrings.text("herald_screens_skip", "Skip") }
    static var gotIt: String { SurveyStrings.text("herald_tooltip_got_it", "Got it") }
    static func progress(_ n: Int, _ of: Int) -> String { String(format: SurveyStrings.text("herald_screens_progress", "Page %1$d of %2$d"), n, of) }
}
#endif
