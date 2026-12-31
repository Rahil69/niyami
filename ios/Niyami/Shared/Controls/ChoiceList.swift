//
//  ChoiceList.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import SwiftUI

/// One thing to choose from a few.
struct Choice<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var icon: String?
    var id: Value { value }
}

struct ChoiceList<Value: Hashable>: View {
    let choices: [Choice<Value>]
    var selected: Value?
    let onPick: (Value) -> Void

    var body: some View {
        VStack(spacing: 10) {
            ForEach(choices) { choice in
                let isOn = choice.value == selected
                Button { onPick(choice.value) } label: {
                    HStack(spacing: 12) {
                        if let icon = choice.icon {
                            Image(systemName: icon).font(.app(16)).frame(width: 24)
                        }
                        Text(choice.title).font(.app(15, .medium)).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        if isOn { Image(systemName: "checkmark").font(.app(14, .semibold)) }
                    }
                    .foregroundStyle(isOn ? .white : HomeStyle.ink)
                    .padding(.horizontal, 16).frame(minHeight: 52)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(isOn ? HomeStyle.sky : HomeStyle.wash))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}

/// A form row that says what's chosen, and opens the choices.
struct ChoiceRow<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let choices: [Choice<Value>]
    @State private var isOpen = false

    var body: some View {
        FormChoice(title: title, value: choices.first { $0.value == selection }?.title ?? "Select") { isOpen = true }
            .sheet(isPresented: $isOpen) {
                HomeSheet(title: title) {
                    ChoiceList(choices: choices, selected: selection) { selection = $0; isOpen = false }
                }
            }
    }
}

/// How a form row that opens something looks.
struct FormChoice: View {
    let title: String
    let value: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).foregroundStyle(HomeStyle.ink)
                Spacer()
                Text(value).foregroundStyle(HomeStyle.dim).multilineTextAlignment(.trailing)
                Image(systemName: "chevron.down").font(.app(11, .semibold)).foregroundStyle(HomeStyle.dim)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
