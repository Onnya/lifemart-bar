import Foundation

/// Only successful API responses go through this state transition.
struct OrderTracking {
    private(set) var order: Order?
    private(set) var lastOrder: Order?
    private(set) var statusChangedAt: Date?
    private(set) var finishedAt: Date?

    var needsHistory: Bool {
        if let order { return !order.stage.isFinal }
        return lastOrder == nil
    }

    /// Returns an order only when a new status warrants a notification.
    mutating func apply(active: Order?, recent: Order?, now: Date) -> Order? {
        // The incomplete list also loses cancelled orders. Require a matching final record.
        let confirmed = recent.flatMap { $0.id == order?.id && $0.stage.isFinal ? $0 : nil }
        if let next = active ?? confirmed {
            let changedOrder = next.id != order?.id
            let changed = changedOrder || next.stage != order?.stage
            if changed { statusChangedAt = now }
            if changedOrder || !next.stage.isFinal { finishedAt = nil }
            if next.stage.isFinal, finishedAt == nil { finishedAt = now }
            order = next
            return changed ? next : nil
        }

        // Retain the completed order in the classic menu independently of Live Activity.
        if let finishedAt, now.timeIntervalSince(finishedAt) < 15 * 60 { return nil }
        if let recent { lastOrder = recent }
        else if finishedAt != nil { lastOrder = order }
        order = nil
        statusChangedAt = nil
        finishedAt = nil
        return nil
    }
}
