//
//  DateSheet.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import SwiftUI

/// Pick a day from today on.
struct DateSheet: View {
    @Binding var date: Date
    var title = "Date"
    let done: () -> Void

    @State private var picked: Date
    /// Any time in the month that's up.
    @State private var month: Date
    private let calendar = Calendar(identifier: .gregorian)

    init(date: Binding<Date>, title: String = "Date", done: @escaping () -> Void) {
        _date = date
        self.title = title
        self.done = done
        _picked = State(initialValue: date.wrappedValue)
        _month = State(initialValue: date.wrappedValue)
    }

    var body: some View {
        HomeSheet(title: title) {
            VStack(spacing: 14) {
                HStack {
                    Text(month, format: .dateTime.month(.wide).year()).font(.app(16, .semibold))
                        .contentTransition(.opacity)
                    Spacer()
                    arrow("chevron.left", "Previous month", by: -1)
                        .disabled(calendar.isDate(month, equalTo: .now, toGranularity: .month))
                    arrow("chevron.right", "Next month", by: 1)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
                    ForEach(0..<7, id: \.self) { i in
                        Text(weekdays[i]).font(.app(12, .medium)).foregroundStyle(HomeStyle.dim).frame(height: 24)
                            .accessibilityHidden(true)
                    }
                    ForEach(0..<42, id: \.self) { cell($0) }
                }
            }
            Button("Done") { date = picked; done() }.buttonStyle(HomeButtonStyle())
        }
    }

    private var weekdays: [String] {
        let names = calendar.veryShortWeekdaySymbols
        return (0..<7).map { names[(firstWeekday - 1 + $0) % 7] }
    }

    private var firstWeekday: Int { Calendar.current.firstWeekday }

    private func arrow(_ icon: String, _ label: String, by amount: Int) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) { month = calendar.date(byAdding: .month, value: amount, to: monthStart) ?? month }
        } label: { MonthArrow(icon: icon) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }

    private var monthStart: Date { calendar.dateInterval(of: .month, for: month)?.start ?? month }

    /// Always six weeks of cells, so the sheet keeps its height from month to month.
    @ViewBuilder private func cell(_ index: Int) -> some View {
        let blanks = (calendar.component(.weekday, from: monthStart) - firstWeekday + 7) % 7
        let length = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 30
        if index >= blanks, index < blanks + length,
           let day = calendar.date(byAdding: .day, value: index - blanks, to: monthStart) {
            let isOn = calendar.isDate(day, inSameDayAs: picked)
            let isPast = day < calendar.startOfDay(for: .now)
            Button { picked = day } label: {
                Text("\(index - blanks + 1)").font(.app(15, isOn || calendar.isDateInToday(day) ? .bold : .medium))
                    .foregroundStyle(isOn ? .white : isPast ? HomeStyle.dim.opacity(0.5) : calendar.isDateInToday(day) ? HomeStyle.sky : HomeStyle.ink)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(isOn ? HomeStyle.sky : .clear))
                    .frame(maxWidth: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isPast)
            .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
            .accessibilityAddTraits(isOn ? .isSelected : [])
        } else {
            Color.clear.frame(height: 40).accessibilityHidden(true)
        }
    }

    private struct MonthArrow: View {
        let icon: String
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            Image(systemName: icon).font(.app(13, .semibold))
                .foregroundStyle(isEnabled ? HomeStyle.ink : HomeStyle.dim.opacity(0.5))
                .frame(width: 38, height: 38).background(Circle().fill(HomeStyle.wash))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
    }
}

/// A form row for a day years away, like a birthday, picked with wheels.
struct DateRow: View {
    let title: String
    @Binding var date: Date
    let range: ClosedRange<Date>
    @State private var isOpen = false

    var body: some View {
        FormChoice(title: title, value: date.formatted(.dateTime.day().month().year())) { isOpen = true }
            .sheet(isPresented: $isOpen) {
                HomeSheet(title: title) {
                    DatePicker(title, selection: $date, in: range, displayedComponents: .date)
                        .datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity)
                    Button("Done") { isOpen = false }.buttonStyle(HomeButtonStyle())
                }
            }
    }
}
