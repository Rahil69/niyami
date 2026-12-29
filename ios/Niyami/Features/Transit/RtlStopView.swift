//
//  RtlStopView.swift
//  Niyami
//
//  Created by Yazak on 30-12-26.
//

import SwiftUI

/// A stop board: every route that calls here and the departures left today.
struct RtlStopView: View {
    let stopId: String
    @State private var store = RtlStore.shared

    @State private var board: StopBoard?
    @State private var error: String?

    var body: some View {
        Group {
            if let board {
                content(board)
            } else if let error {
                Failure(message: error) { Task { await load() } }
            } else {
                ProgressView().tint(Theme.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(SeaBackground())
        .navigationTitle(board?.stop.name ?? "Stop")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: stopId) { await load() }
    }

    private func content(_ board: StopBoard) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                Text(board.stop.name).font(.niyamiDisplay).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)

                if board.calls.isEmpty {
                    Text("No routes call here today.").font(.niyamiBody).foregroundStyle(Theme.inkDim)
                }
                ForEach(board.calls, id: \.line.id) { call in
                    callCard(call)
                }
            }
            .padding(.horizontal, Theme.Metric.gutter)
            .padding(.top, 8).padding(.bottom, 24)
        }
    }

    private func callCard(_ call: StopCall) -> some View {
        let color = Color(rtlHex: call.line.color)
        let times = Array(call.departures.sorted().prefix(8))
        return VStack(alignment: .leading, spacing: 12) {
            NavigationLink(value: TransitDestination.line(call.line.id)) {
                HStack(spacing: 12) {
                    Text(call.line.number)
                        .font(.app(14, .bold)).foregroundStyle(.white)
                        .frame(minWidth: 44, minHeight: 32).padding(.horizontal, 8)
                        .background(RoundedRectangle(cornerRadius: 9).fill(color))
                    Text(call.line.name).font(.app(15, .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right").font(.app(12, .semibold)).foregroundStyle(Theme.inkFaint)
                }
            }
            .buttonStyle(.plain)

            if times.isEmpty {
                Text("No more departures today.").font(.niyamiCaption).foregroundStyle(Theme.inkFaint)
            } else {
                FlowTimes(times: times)
            }
        }
        .padding(16)
        .cardStyle()
    }
}

/// Wraps departure-time chips onto as many lines as needed.
private struct FlowTimes: View {
    let times: [String]

    var body: some View {
        let rows = times.chunked(into: 4)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { t in
                        Text(t)
                            .font(.app(13, .semibold)).foregroundStyle(Theme.ink)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().fill(Theme.surfaceHi))
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}

extension RtlStopView {
    private func load() async {
        error = nil
        do { board = try await store.stop(stopId) }
        catch let err { error = (err as? TransportError)?.errorDescription ?? "Couldn't load this stop." }
    }
}
