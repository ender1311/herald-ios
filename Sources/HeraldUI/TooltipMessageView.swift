#if os(iOS)
import HeraldSDK
import SwiftUI
import UIKit

extension Herald {
    /// Registers `view` as the anchor `id` that tooltip messages point at (for example `"log-workout"`). Call it once
    /// the view is on screen (`viewDidAppear`); Herald keeps a weak reference. A tooltip whose anchor isn't on screen
    /// waits until it is, until the message expires.
    @MainActor
    public static func registerAnchor(_ id: String, _ view: UIView) {
        TooltipAnchors.views[id] = WeakView(view: view)
        // A tooltip may be waiting for this anchor.
        if TooltipAnchors.waiting.remove(id) != nil { Herald.shared.showNext() }
    }
}

struct WeakView {
    weak var view: UIView?
}

@MainActor
enum TooltipAnchors {
    static var views: [String: WeakView] = [:]
    /// Anchors a tooltip couldn't show for, so registering one retries it.
    static var waiting: Set<String> = []

    /// The anchor's frame in screen points while it is visible in a window, else nil.
    static func frame(_ id: String) -> CGRect? {
        guard let view = views[id]?.view, let window = view.window, !view.isHidden, view.alpha > 0.01 else { return nil }
        let rect = view.convert(view.bounds, to: nil)
        // The overlay window covers the same screen as the app's window, so window points line up.
        return window.bounds.intersects(rect) ? rect : nil
    }
}

/// A small bubble pointing at the app's registered anchor view: below it when the anchor is in the top half of the
/// screen, above it otherwise. Title, body and one button (Got it when the message has none). Tapping outside the
/// bubble dismisses.
public struct TooltipMessageView: View {
    let message: InAppMessage
    let actions: InAppMessageActions
    @Environment(\.heraldTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme

    public init(message: InAppMessage, actions: InAppMessageActions) {
        self.message = message
        self.actions = actions
    }

    public var body: some View {
        let colors = MessageColors(style: message.style, theme: theme, colorScheme: colorScheme)
        GeometryReader { geo in
            // Read on every layout: a view that left the screen after the tooltip showed closes it.
            if let frame = TooltipAnchors.frame(message.content.tooltipAnchor ?? "") {
                let origin = geo.frame(in: .global).origin
                placed(frame.offsetBy(dx: -origin.x, dy: -origin.y), in: geo.size, colors: colors)
            } else {
                Color.clear.onAppear { actions.dismiss() }
            }
        }
        .ignoresSafeArea()
    }

    private func placed(_ anchor: CGRect, in size: CGSize, colors: MessageColors) -> some View {
        let below = anchor.midY < size.height / 2
        let width = min(300, size.width - theme.spacing * 2)
        let left = min(max(anchor.midX - width / 2, theme.spacing), size.width - width - theme.spacing)
        let tip = min(max(anchor.midX - left, 16), width - 16)
        return ZStack(alignment: below ? .topLeading : .bottomLeading) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { actions.dismiss() }
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                if below { arrow(colors, up: true, at: tip) }
                // Scrolls when large text makes it taller than the room beside the anchor.
                ViewThatFits(in: .vertical) {
                    bubble(colors)
                    ScrollView { bubble(colors) }
                }
                .frame(maxHeight: max(120, below ? size.height - anchor.maxY - 24 : anchor.minY - 24))
                if !below { arrow(colors, up: false, at: tip) }
            }
            .frame(width: width)
            .padding(.leading, left)
            .padding(below ? .top : .bottom, below ? anchor.maxY + 4 : size.height - anchor.minY + 4)
        }
    }

    private func bubble(_ colors: MessageColors) -> some View {
        let button = message.content.buttons.first
        return VStack(alignment: .leading, spacing: 8) {
            MessageText(message: message, colors: colors, alignment: .leading)
            Button {
                if let button { actions.buttonClicked(button) } else { actions.dismiss() }
            } label: {
                Text(button?.text ?? ScreensStrings.gotIt)
                    .font(theme.typography.button)
                    .foregroundStyle(colors.buttonText)
                    .frame(minWidth: 44, minHeight: 44)
                    .padding(.horizontal, theme.spacing)
                    .background(colors.button)
                    .clipShape(RoundedRectangle(cornerRadius: colors.cornerRadius, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(theme.spacing)
        .background(colors.background)
        .clipShape(RoundedRectangle(cornerRadius: colors.cornerRadius, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 8, y: 2)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { actions.dismiss() }
    }

    private func arrow(_ colors: MessageColors, up: Bool, at x: CGFloat) -> some View {
        Path { p in
            p.move(to: CGPoint(x: 0, y: up ? 8 : 0))
            p.addLine(to: CGPoint(x: 8, y: up ? 0 : 8))
            p.addLine(to: CGPoint(x: 16, y: up ? 8 : 0))
            p.closeSubpath()
        }
        .fill(colors.background)
        .frame(width: 16, height: 8)
        .offset(x: x - 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true)
    }
}
#endif
