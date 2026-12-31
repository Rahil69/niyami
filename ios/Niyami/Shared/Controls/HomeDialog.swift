//
//  HomeDialog.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import SwiftUI

/// A question or a message over the whole app.
struct HomeDialog {
    struct Action {
        let title: String
        let run: () -> Void
    }

    let title: String
    var message = ""
    /// The first is the black button. With `isChoice` they all weigh the same.
    let actions: [Action]
    var isChoice = false
    /// Puts a Cancel under them, and lets a tap outside do the same.
    var onCancel: (() -> Void)?

    static func notice(_ title: String, _ message: String, onClose: @escaping () -> Void) -> HomeDialog {
        HomeDialog(title: title, message: message, actions: [.init(title: "OK", run: onClose)])
    }

    fileprivate var key: String { ([title, message] + actions.map(\.title)).joined(separator: "\n") }
}

/// The dialogs that are up. They're drawn by the root view and not presented, so
/// they can't get in the way of a sheet that's opening or closing.
@Observable
private final class Dialogs {
    static let shared = Dialogs()
    var open: [(owner: UUID, dialog: HomeDialog)] = []

    func set(_ dialog: HomeDialog?, for owner: UUID) {
        open.removeAll { $0.owner == owner }
        if let dialog { open.append((owner, dialog)) }
    }
}

extension View {
    /// Shows `dialog` for as long as there is one.
    func homeDialog(_ dialog: HomeDialog?) -> some View { modifier(DialogSource(dialog: dialog)) }
}

private struct DialogSource: ViewModifier {
    let dialog: HomeDialog?
    @State private var owner = UUID()

    func body(content: Content) -> some View {
        content
            .onChange(of: dialog?.key) { Dialogs.shared.set(dialog, for: owner) }
            .onAppear { Dialogs.shared.set(dialog, for: owner) }
            .onDisappear { Dialogs.shared.set(nil, for: owner) }
    }
}

/// Where dialogs are drawn: once, over everything else in the app.
struct DialogHost: View {
    @AccessibilityFocusState private var isRead: Bool

    var body: some View {
        let top = Dialogs.shared.open.last
        ZStack(alignment: .bottom) {
            if let top {
                Color.black.opacity(0.35).ignoresSafeArea()
                    .onTapGesture { top.dialog.onCancel?() }
                    .accessibilityHidden(true)
                    .transition(.opacity)
                card(top.dialog)
                    .id(top.owner)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.28), value: top?.dialog.key)
        .onChange(of: top?.dialog.key) { _, key in
            guard key != nil else { return }
            // The keyboard would cover it.
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            isRead = true
        }
    }

    private func card(_ dialog: HomeDialog) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text(dialog.title).font(.app(20, .bold)).foregroundStyle(HomeStyle.ink)
                    .accessibilityAddTraits(.isHeader).accessibilityFocused($isRead)
                if !dialog.message.isEmpty {
                    ViewThatFits(in: .vertical) {
                        text(dialog.message)
                        ScrollView { text(dialog.message) }
                    }
                    .frame(maxHeight: 320)
                }
            }
            VStack(spacing: 10) {
                if dialog.isChoice {
                    ChoiceList(choices: dialog.actions.indices.map { Choice(value: $0, title: dialog.actions[$0].title) }) {
                        dialog.actions[$0].run()
                    }
                } else {
                    ForEach(dialog.actions.indices, id: \.self) { i in
                        Button(dialog.actions[i].title, action: dialog.actions[i].run).buttonStyle(HomeButtonStyle())
                    }
                }
                if let cancel = dialog.onCancel {
                    Button(action: cancel) {
                        Text("Cancel").font(.app(15, .medium)).foregroundStyle(HomeStyle.dim)
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(22)
        .frame(maxWidth: 460)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(HomeStyle.page))
        .padding(.horizontal, 12).padding(.bottom, 4)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { (dialog.onCancel ?? dialog.actions.first?.run)?() }
    }

    private func text(_ message: String) -> some View {
        Text(message).font(.app(15)).foregroundStyle(HomeStyle.dim)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
