import ActivityKit
import SwiftUI
import WidgetKit

private struct RemainingTime: View {
    let interval: ClosedRange<Date>
    var body: some View {
        Text(timerInterval: interval, countsDown: true)
            .monospacedDigit()
            .lineLimit(1)
            .multilineTextAlignment(.trailing)
            .frame(width: interval.upperBound.timeIntervalSince(interval.lowerBound) >= 3600 ? 66 : 48)
    }
}

private struct Steps: View {
    let status: DeliveryStatus
    let current: Int

    var body: some View {
        HStack(spacing: 0) {
            ForEach(status.steps.indices, id: \.self) { index in
                if index > 0 {
                    Capsule()
                        .fill(index <= current ? Color.green : .secondary.opacity(0.25))
                        .frame(height: 3)
                }
                Image(systemName: status.steps[index].symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .foregroundStyle(index == current ? Color.black : index < current ? .green : .secondary)
                    .background(index == current ? Color.green : Color.secondary.opacity(0.12), in: Circle())
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Этап \(current + 1) из \(status.steps.count)")
    }
}

private struct DeliveryCard: View {
    let status: DeliveryStatus
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Жизньмарт", systemImage: "leaf.fill")
                        .font(.caption.bold()).foregroundStyle(.green)
                    Text(status.phase.title).font(.headline).lineLimit(2)
                }
                Spacer(minLength: 4)
                if stale {
                    Text("Данные устарели").font(.caption).foregroundStyle(.secondary)
                } else if let interval = status.countdown(at: Date()) {
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(status.pickup ? "До выдачи" : "До доставки")
                            .font(.caption).foregroundStyle(.secondary)
                        RemainingTime(interval: interval).font(.headline)
                    }
                } else if status.eta != nil {
                    Text("Уточняем время").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let current = status.step {
                Steps(status: status, current: current)
            }
        }.padding()
    }
}

@main struct LiveWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: OrderActivity.self) { context in
            DeliveryCard(status: context.state, stale: context.isStale)
                .widgetURL(URL(string: "lifemartbar://order"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    DeliveryCard(status: context.state, stale: context.isStale)
                }
            } compactLeading: {
                Image(systemName: context.state.phase.symbol)
                    .foregroundStyle(.green).accessibilityLabel(context.state.phase.title)
            } compactTrailing: {
                if context.isStale {
                    Image(systemName: "exclamationmark.triangle")
                } else if let interval = context.state.countdown(at: Date()) {
                    RemainingTime(interval: interval)
                } else {
                    switch context.state.phase {
                    case .delivered: Text("Готово")
                    case .ready: Text("Забрать")
                    default: Text(context.state.phase.title).lineLimit(1)
                    }
                }
            } minimal: {
                Image(systemName: context.state.phase.symbol).accessibilityLabel(context.state.phase.title)
            }
            .widgetURL(URL(string: "lifemartbar://order"))
        }
    }
}
