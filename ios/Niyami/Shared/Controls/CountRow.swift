//
//  CountRow.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import SwiftUI

/// A number with a minus and a plus.
struct CountRow: View {
    let title: String
    @Binding var count: Int
    let range: ClosedRange<Int>

    var body: some View {
        HStack(spacing: 4) {
            Text(title).foregroundStyle(HomeStyle.ink)
            Spacer()
            step("minus", by: -1)
            Text("\(count)").font(.app(17, .semibold)).monospacedDigit()
                .contentTransition(.numericText(value: Double(count)))
                .frame(minWidth: 30)
            step("plus", by: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title).accessibilityValue("\(count)")
        .accessibilityAdjustableAction { change(by: $0 == .increment ? 1 : -1) }
    }

    private func step(_ icon: String, by amount: Int) -> some View {
        let can = range.contains(count + amount)
        return Button { change(by: amount) } label: {
            Image(systemName: icon).font(.app(14, .semibold))
                .foregroundStyle(can ? HomeStyle.ink : HomeStyle.dim.opacity(0.5))
                .frame(width: 38, height: 38).background(Circle().fill(HomeStyle.wash))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        // Not the row's own tap, when it's in a form.
        .buttonStyle(.borderless)
        .disabled(!can)
    }

    private func change(by amount: Int) {
        guard range.contains(count + amount) else { return }
        withAnimation(.snappy(duration: 0.2)) { count += amount }
    }
}
