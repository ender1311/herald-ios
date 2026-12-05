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

    public init(message: InAppMessage, actions: InAppMessageActions) {
        self.message = message
        self.actions = actions
    }

    private var survey: InAppSurvey { message.content.survey ?? InAppSurvey(id: "", key: "", questions: []) }

    public var body: some View {
        let colors = MessageColors(style: message.style, theme: theme, colorScheme: colorScheme)
        let content = VStack(alignment: .leading, spacing: theme.spacing) {
            if thanking, let thanks = survey.thankYou {
                Text(thanks.title).font(theme.typography.title).accessibilityAddTraits(.isHeader)
                if let body = thanks.body { Text(body).font(theme.typography.body) }
                primary(SurveyStrings.done, colors: colors) { actions.dismiss() }
            } else if index < survey.questions.count {
                question(survey.questions[index], colors: colors)
            }
        }
        .foregroundStyle(colors.text)
        .padding(theme.spacing * 1.5)
        .padding(.top, max(theme.spacing, 44 - theme.spacing * 0.5))
        ZStack {
            theme.colors(for: colorScheme).scrim
                .ignoresSafeArea()
                .onTapGesture { actions.dismiss() }
                .accessibilityHidden(true)
            ZStack(alignment: .topTrailing) {
                ViewThatFits(in: .vertical) {
                    content
                    ScrollView { content }
                }
                CloseButton(tint: colors.text, actions: actions)
            }
            .frame(maxWidth: 420)
            .background(colors.background)
            .clipShape(RoundedRectangle(cornerRadius: colors.cornerRadius, style: .continuous))
            .padding(theme.spacing * 1.5)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }

    @ViewBuilder
    private func question(_ q: InAppSurvey.Question, colors: MessageColors) -> some View {
        if survey.questions.count > 1 {
            Text(SurveyStrings.progress(index + 1, survey.questions.count)).font(theme.typography.caption)
        }
        Text(askingFeedback ? SurveyStrings.feedbackPrompt : SurveyStrings.withAppName(q.prompt))
            .font(theme.typography.title)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        switch q.type {
        case .nps:
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 6) {
                ForEach(0...10, id: \.self) { n in choice("\(n)", selected: number == n, colors: colors) { number = n } }
            }
            HStack {
                Text(SurveyStrings.notLikely)
                Spacer()
                Text(SurveyStrings.veryLikely)
            }
            .font(theme.typography.caption)
            primary(nextLabel, colors: colors, enabled: number != nil) { answer(q, .number(Double(number ?? 0))) }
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
            primary(nextLabel, colors: colors, enabled: number != nil) { answer(q, .number(Double(number ?? 0))) }
        case .singleChoice, .multipleChoice:
            ForEach(q.choices, id: \.self) { c in
                choice(c, selected: picked.contains(c), colors: colors, leading: true) {
                    if q.type == .singleChoice {
                        picked = [c]
                    } else if picked.contains(c) {
                        picked.remove(c)
                    } else {
                        picked.insert(c)
                    }
                }
            }
            primary(nextLabel, colors: colors, enabled: !picked.isEmpty) {
                // Multiple choice keeps the author's order.
                let chosen = q.choices.filter(picked.contains)
                answer(q, q.type == .singleChoice ? .string(chosen.first ?? "") : .array(chosen.map(HeraldValue.string)))
            }
        case .text:
            textBox(colors: colors)
            primary(nextLabel, colors: colors, enabled: !trimmed.isEmpty) { answer(q, .string(trimmed)) }
        case .appRating:
            if askingFeedback {
                textBox(colors: colors)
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

    private func choice(_ label: String, selected: Bool, colors: MessageColors, leading: Bool = false, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(label)
                .font(theme.typography.body)
                .foregroundStyle(selected ? colors.buttonText : colors.text)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: leading ? .leading : .center)
                .padding(.horizontal, leading ? 12 : 0)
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
                .foregroundStyle(colors.buttonText)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(colors.button)
                .clipShape(RoundedRectangle(cornerRadius: colors.cornerRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
    }

    private func secondary(_ label: String, colors: MessageColors, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(label).font(theme.typography.button).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
