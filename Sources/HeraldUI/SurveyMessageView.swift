#if os(iOS)
import HeraldSDK
import StoreKit
import SwiftUI

/// A survey in a centered card over a dimmed background: one question at a time with Next (Submit on the last), then
/// the thank-you screen when the survey has one. Each answer is sent as it is given (`logSurveyAnswer`), so a person
/// who stops halfway still counts. An app rating asks "Yes / Not really": Yes opens the App Store rating prompt, Not
/// really asks for feedback. The close button and the dimmed area dismiss.
public struct SurveyMessageView: View {
    let message: InAppMessage
    let actions: InAppMessageActions
    @Environment(\.heraldTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @State private var index = 0
    @State private var number: Int?
    @State private var picked: Set<String> = []
    @State private var text = ""
    @State private var askingFeedback = false
    @State private var thanking = false
    /// The scrolling content's frame in the scroll view's space, and how tall the scroll view is.
    @State private var contentFrame: CGRect = .zero
    @State private var visibleHeight: CGFloat = 0

    public init(message: InAppMessage, actions: InAppMessageActions) {
        self.message = message
        self.actions = actions
    }

    private var survey: InAppSurvey { message.content.survey ?? InAppSurvey(id: "", key: "", questions: []) }

    public var body: some View {
        let colors = MessageColors(style: message.style, theme: theme, colorScheme: colorScheme)
        let pad = theme.spacing * 1.5
        let content = VStack(alignment: .leading, spacing: theme.spacing) { page(colors: colors) }
            .foregroundStyle(colors.text)
            .padding(.horizontal, pad)
            .padding(.bottom, theme.spacing)
        ZStack {
            theme.colors(for: colorScheme).scrim
                .ignoresSafeArea()
                .onTapGesture { actions.dismiss() }
                .accessibilityHidden(true)
            // The progress label shares the close button's row; the answers scroll at large text sizes while the
            // header and the primary button stay put inside the card.
            VStack(spacing: 0) {
                HStack {
                    if !thanking, survey.questions.count > 1 {
                        Text(SurveyStrings.progress(index + 1, survey.questions.count))
                            .font(theme.typography.caption)
                            .foregroundStyle(colors.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    CloseButton(tint: colors.text, actions: actions)
                }
                .padding(.leading, pad)
                .padding(.trailing, 4)
                .padding(.top, 4)
                // As tall as the content, and scrolling once that is more than the card has room for.
                ScrollView {
                    content.background(GeometryReader { g in
                        Color.clear.preference(key: ContentFrame.self, value: g.frame(in: .named("heraldSurveyScroll")))
                    })
                }
                .coordinateSpace(name: "heraldSurveyScroll")
                .frame(maxHeight: contentFrame.height)
                .background(GeometryReader { g in
                    Color.clear.onAppear { visibleHeight = g.size.height }.onChange(of: g.size.height) { visibleHeight = $0 }
                })
                // A fade at the bottom while more content is below.
                .overlay(alignment: .bottom) {
                    if contentFrame.maxY > visibleHeight + 1 {
                        LinearGradient(colors: [colors.background.opacity(0), colors.background], startPoint: .top, endPoint: .bottom)
                            .frame(height: 24)
                            .allowsHitTesting(false)
                    }
                }
                .onPreferenceChange(ContentFrame.self) { contentFrame = $0 }
                VStack(spacing: 8) { footer(colors: colors) }
                    .padding(.horizontal, pad)
                    .padding(.top, 12)
                    .padding(.bottom, pad)
            }
            .frame(maxWidth: 420)
            .background(colors.background)
            .clipShape(RoundedRectangle(cornerRadius: colors.cornerRadius, style: .continuous))
            .padding(pad)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }

    private var current: InAppSurvey.Question? { index < survey.questions.count ? survey.questions[index] : nil }

    /// The scrolling part: the question (or thank-you text) and its answers.
    @ViewBuilder
    private func page(colors: MessageColors) -> some View {
        if thanking, let thanks = survey.thankYou {
            Text(SurveyStrings.withAppName(thanks.title)).font(theme.typography.title).accessibilityAddTraits(.isHeader)
            if let body = thanks.body { Text(SurveyStrings.withAppName(body)).font(theme.typography.body) }
        } else if let q = current {
            Text(askingFeedback ? SurveyStrings.feedbackPrompt : SurveyStrings.withAppName(q.prompt))
                .font(theme.typography.title)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            switch q.type {
            case .nps:
                NPSGrid(spacing: 6) {
                    ForEach(0...10, id: \.self) { n in choice("\(n)", selected: number == n, colors: colors, singleLine: true) { number = n } }
                }
                // Side by side when they fit, else stacked (left, then right aligned) at large text sizes.
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text(SurveyStrings.notLikely).fixedSize()
                        Spacer(minLength: 8)
                        Text(SurveyStrings.veryLikely).fixedSize()
                    }
                    VStack(spacing: 2) {
                        Text(SurveyStrings.notLikely).frame(maxWidth: .infinity, alignment: .leading)
                        Text(SurveyStrings.veryLikely).frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
                .font(theme.typography.caption)
            case .rating:
                HStack(spacing: 8) {
                    ForEach(1...5, id: \.self) { n in
                        Button { number = n } label: {
                            Image(systemName: n <= (number ?? 0) ? "star.fill" : "star")
                                .font(.title2)
                                .foregroundStyle(colors.button)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(SurveyStrings.stars(n)))
                        .accessibilityAddTraits(number == n ? .isSelected : [])
                    }
                }
                .frame(maxWidth: .infinity)
            case .singleChoice, .multipleChoice:
                ForEach(q.choices, id: \.self) { c in
                    choice(SurveyStrings.withAppName(c), selected: picked.contains(c), colors: colors, leading: true) {
                        if q.type == .singleChoice {
                            picked = [c]
                        } else if picked.contains(c) {
                            picked.remove(c)
                        } else {
                            picked.insert(c)
                        }
                    }
                }
            case .text:
                textBox(colors: colors)
            case .appRating:
                if askingFeedback { textBox(colors: colors) }
            }
        }
    }

    /// The pinned buttons under the scrolling part.
    @ViewBuilder
    private func footer(colors: MessageColors) -> some View {
        if thanking {
            primary(SurveyStrings.done, colors: colors) { actions.dismiss() }
        } else if let q = current {
            switch q.type {
            case .nps, .rating:
                primary(nextLabel, colors: colors, enabled: number != nil) { answer(q, .number(Double(number ?? 0))) }
            case .singleChoice, .multipleChoice:
                primary(nextLabel, colors: colors, enabled: !picked.isEmpty) {
                    // Multiple choice keeps the author's order.
                    let chosen = q.choices.filter(picked.contains)
                    answer(q, q.type == .singleChoice ? .string(chosen.first ?? "") : .array(chosen.map(HeraldValue.string)))
                }
            case .text:
                primary(nextLabel, colors: colors, enabled: !trimmed.isEmpty) { answer(q, .string(trimmed)) }
            case .appRating:
                if askingFeedback {
                    primary(SurveyStrings.send, colors: colors, enabled: !trimmed.isEmpty) {
                        Herald.shared.logSurveyAnswer(message, questionId: InAppSurvey.feedbackId(q), answer: .string(trimmed))
                        finish()
                    }
                } else {
                    primary(SurveyStrings.yes, colors: colors) {
                        answer(q, .string("yes"), advance: false)
                        if let scene = HeraldInAppPresenter.activeScene() { AppStore.requestReview(in: scene) }
                        finish()
                    }
                    secondary(SurveyStrings.notReally, colors: colors) {
                        answer(q, .string("no"), advance: false)
                        askingFeedback = true
                    }
                }
            }
        }
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var nextLabel: String { index == survey.questions.count - 1 ? SurveyStrings.submit : SurveyStrings.next }

    private func answer(_ q: InAppSurvey.Question, _ value: HeraldValue, advance: Bool = true) {
        Herald.shared.logSurveyAnswer(message, questionId: q.key, answer: value)
        actions.clicked(buttonId: q.key)
        guard advance else { return }
        if index == survey.questions.count - 1 {
            finish()
        } else {
            index += 1
            number = nil
            picked = []
            text = ""
            UIAccessibility.post(notification: .screenChanged, argument: nil)
        }
    }

    private func finish() {
        if survey.thankYou != nil {
            thanking = true
            UIAccessibility.post(notification: .screenChanged, argument: nil)
        } else {
            actions.dismiss()
        }
    }

    private func textBox(colors: MessageColors) -> some View {
        TextField("", text: $text, axis: .vertical)
            .lineLimit(3...6)
            .font(theme.typography.body)
            .padding(10)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(colors.text.opacity(0.3)))
            .accessibilityLabel(Text(askingFeedback ? SurveyStrings.feedbackPrompt : SurveyStrings.withAppName(survey.questions[index].prompt)))
    }

    private func choice(
        _ label: String, selected: Bool, colors: MessageColors, leading: Bool = false, singleLine: Bool = false,
        tap: @escaping () -> Void
    ) -> some View {
        Button(action: tap) {
            Text(label)
                .font(theme.typography.body)
                .lineLimit(singleLine ? 1 : nil)
                .minimumScaleFactor(singleLine ? 0.6 : 1)
                .multilineTextAlignment(leading ? .leading : .center)
                .fixedSize(horizontal: false, vertical: !singleLine)
                .foregroundStyle(selected ? colors.buttonText : colors.text)
                .padding(.vertical, 12)
                .padding(.horizontal, leading ? 12 : 2)
                .frame(maxWidth: .infinity, minHeight: 44, maxHeight: singleLine ? .infinity : nil, alignment: leading ? .leading : .center)
                .background(selected ? colors.button : Color.clear)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? colors.button : colors.text.opacity(0.3)))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func primary(_ label: String, colors: MessageColors, enabled: Bool = true, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(label)
                .font(theme.typography.button)
                // Disabled: the fill at 40% with the label in the card's text color at 60%, at least 3:1 in light and dark.
                .foregroundStyle(enabled ? colors.buttonText : colors.text.opacity(0.6))
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(colors.button.opacity(enabled ? 1 : 0.4))
                .clipShape(RoundedRectangle(cornerRadius: colors.cornerRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        // .plain would dim a disabled button again on top of the colors above.
        .buttonStyle(UndimmedButtonStyle())
        .disabled(!enabled)
    }

    private func secondary(_ label: String, colors: MessageColors, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(label).font(theme.typography.button).foregroundStyle(colors.text)
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Draws the label as is: no pressed or disabled dimming, so the disabled colors are exactly the ones set.
private struct UndimmedButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

private struct ContentFrame: PreferenceKey {
    static let defaultValue: CGRect = .zero
    // Siblings without the preference report .zero; keep the one real frame.
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

/// The NPS scale: 0–5 on the first row and 6–10 centered under it, every cell the same width and each row as tall as its
/// tallest cell.
struct NPSGrid: Layout {
    var spacing: CGFloat

    private func cell(_ width: CGFloat) -> CGFloat { max(0, (width - spacing * 5) / 6) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        let w = cell(width)
        let rows = [subviews.prefix(6), subviews.dropFirst(6)]
        let height = rows.map { row in row.map { $0.sizeThatFits(.init(width: w, height: nil)).height }.max() ?? 0 }
        return CGSize(width: width, height: height.reduce(0, +) + spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let w = cell(bounds.width)
        var y = bounds.minY
        for row in [subviews.prefix(6), subviews.dropFirst(6)] {
            let h = row.map { $0.sizeThatFits(.init(width: w, height: nil)).height }.max() ?? 0
            // A short row is centered: half a cell plus half a gap in from each side per missing cell.
            var x = bounds.minX + CGFloat(6 - row.count) * (w + spacing) / 2
            for v in row {
                v.place(at: CGPoint(x: x, y: y), proposal: .init(width: w, height: h))
                x += w + spacing
            }
            y += h + spacing
        }
    }
}

/// The survey's fixed copy: English unless the app's `Localizable.strings` (main bundle) defines the `herald_survey_*`
/// key, the same keys Android's herald-ui strings use. `herald_survey_progress` takes two integers (`%1$d of %2$d`)
/// and `herald_survey_stars` one (`%d stars`; a `.stringsdict` entry can pluralize it).
enum SurveyStrings {
    static func text(_ key: String, _ english: String, bundle: Bundle = .main) -> String {
        bundle.localizedString(forKey: key, value: english, table: nil)
    }

    static var next: String { text("herald_survey_next", "Next") }
    static var submit: String { text("herald_survey_submit", "Submit") }
    static var done: String { text("herald_survey_done", "Done") }
    static var send: String { text("herald_survey_send", "Send") }
    static var yes: String { text("herald_survey_yes", "Yes") }
    static var notReally: String { text("herald_survey_not_really", "Not really") }
    static var notLikely: String { text("herald_survey_not_likely", "Not likely") }
    static var veryLikely: String { text("herald_survey_very_likely", "Very likely") }
    static var feedbackPrompt: String { text("herald_survey_feedback", "What could we do better?") }
    static func progress(_ n: Int, _ of: Int) -> String { String(format: text("herald_survey_progress", "%1$d of %2$d"), n, of) }
    static func stars(_ n: Int) -> String { String(format: text("herald_survey_stars", n == 1 ? "%d star" : "%d stars"), n) }

    static func withAppName(_ prompt: String, bundle: Bundle = .main) -> String {
        let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String) ?? "the app"
        return prompt.replacingOccurrences(of: "{app}", with: name)
    }
}
#endif
