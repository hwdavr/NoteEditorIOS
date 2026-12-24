import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Centered failure and conflict dialog over its own scrim; the last action is the primary one.
struct EditorDialog: View {
    struct Action: Identifiable {
        let label: LocalizedStringKey
        let id: String
        var destructive = false
        /// A lone action that only closes the dialog is not drawn as the main one.
        var secondary = false
        let run: () -> Void

        init(_ label: LocalizedStringKey, _ id: String, destructive: Bool = false, secondary: Bool = false,
             _ run: @escaping () -> Void) {
            self.label = label
            self.id = id
            self.destructive = destructive
            self.secondary = secondary
            self.run = run
        }
    }

    /// The conflict prompt has its own frame: a wider card, a regular title and ink message.
    enum Style { case failure, conflict }

    let title: LocalizedStringKey
    let message: LocalizedStringKey
    var style = Style.failure
    var identifier: String?
    /// Centres a lone action; it sits at the trailing edge otherwise.
    var centered = false
    let actions: [Action]

    private var conflict: Bool { style == .conflict }

    var body: some View {
        ZStack {
            // Drawn over the header too, without taking its touches: Back keeps the draft and leaves.
            (conflict ? Color.black.opacity(0.32) : ThemeColors.scrim)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: conflict ? 18 : 20, weight: conflict ? .regular : .semibold))
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .font(.system(size: 14))
                .foregroundStyle(conflict ? ThemeColors.textPrimary : ThemeColors.textSecondary)
                .padding(.top, conflict ? 16 : 14)
            HStack(spacing: 16) {
                if actions.count == 1 { Spacer(minLength: 0) }
                ForEach(actions) { button($0) }
                if actions.count == 1 && centered { Spacer(minLength: 0) }
            }
            .padding(.top, conflict ? 16 : actions.count > 1 ? 46 : 24)
        }
        .foregroundStyle(ThemeColors.textPrimary)
        .padding(24)
        .frame(maxWidth: 342, alignment: .leading)
        .background(ThemeColors.surface, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, conflict ? 24 : 30)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier(identifier ?? "")
    }

    private func button(_ action: Action) -> some View {
        let primary = action.id == actions.last?.id && !action.secondary
        return Button(action: action.run) {
            Text(action.label)
                .font(.system(size: 14, weight: primary ? .bold : .regular))
                .frame(maxWidth: actions.count > 1 ? .infinity : 108, minHeight: 48)
                .foregroundStyle(primary ? ThemeColors.onPrimary
                                 : action.destructive ? ThemeColors.error : ThemeColors.textPrimary)
                .background(primary ? ThemeColors.primary : AppColors.gray, in: RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityIdentifier(action.id)
    }
}

/// The losing draft, read-only, for manual copying into the latest saved version.
struct ConflictDraftView: View {
    let model: EditorViewModel
    @ScaledMetric(relativeTo: .body) private var bodySize: CGFloat = 14
    @ScaledMetric(relativeTo: .title) private var titleSize: CGFloat = 24
    @State private var draftBody = AttributedString()

    /// The draft's body as shown: a formula this app can draw reads as its source, any other is marked unavailable.
    static func draftBody(of model: EditorViewModel, size: CGFloat) async -> AttributedString {
        let body = model.state.draftText?.styledBody ?? .empty
        let supported = await model.supportedFormulas(among: body.formulas.map(\.source))
        return MarkStyle(size: size, lineSpacing: 7).swiftUIText(body, supported: supported)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("editor_your_draft").font(.system(size: bodySize))
                        .foregroundStyle(ThemeColors.textSecondary)
                    Text(model.state.draftText?.title ?? "").font(.system(size: titleSize, weight: .bold))
                        .accessibilityIdentifier("editor_draft_title")
                    Text(draftBody).font(.system(size: bodySize)).lineSpacing(7)
                        // 24 pt lines as in the frame: 7 pt spacing, 3.5 pt above and below.
                        .padding(.vertical, 3.5)
                        .accessibilityIdentifier("editor_draft_body")
                        .tint(ThemeColors.primary)
                        .environment(\.openURL, OpenURLAction { url in
                            guard let target = NoteLinkURL.target(of: url) else { return .discarded }
                            Task { await model.openLink(target) }
                            return .handled
                        })
                }
                .textSelection(.enabled)
                HStack(spacing: 16) {
                    EditorButton(label: "editor_copy_label", identifier: "editor_copy_draft", primary: true,
                                   action: copy)
                    EditorButton(label: "editor_view_latest", identifier: "editor_view_latest", primary: false,
                                   action: model.viewLatest)
                }
            }
            .foregroundStyle(ThemeColors.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 20, leading: 16, bottom: 16, trailing: 16))
        }
        .task(id: bodySize) {
            draftBody = await Self.draftBody(of: model, size: bodySize)
        }
    }

    /// Kept off other devices: the text is the user's unsaved note content.
    private func copy() {
        guard model.state.draftText != nil else { return }
        let body = model.draftPlainText
        UIPasteboard.general.setItems([[UTType.plainText.identifier: body]],
                                      options: [.localOnly: true])
    }
}

/// A 48 pt retry or recovery action; it shares its row's width equally.
struct EditorButton: View {
    let label: LocalizedStringKey
    let identifier: String
    let primary: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 14, weight: primary ? .bold : .regular))
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(primary ? ThemeColors.onPrimary : ThemeColors.textPrimary)
                .background(primary ? ThemeColors.primary : AppColors.gray, in: RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityIdentifier(identifier)
    }
}
