import AppKit
#if LIVE_ACTIVITIES
import ActivityKit
#endif

struct LiveDelivery: Equatable {
    let id: Int
    let status: DeliveryStatus
    let expires: Date?

    init?(_ order: Order?, finishedAt: Date?, now: Date) {
        guard let order else { return nil }
        if order.stage.isFinal {
            guard let finishedAt else { return nil }
            let deadline = finishedAt.addingTimeInterval(60)
            guard now < deadline else { return nil }
            expires = deadline
        } else {
            expires = nil
        }
        id = order.id
        status = order.deliveryStatus
    }
}

#if LIVE_ACTIVITIES
@available(macOS 27.3, *)
@MainActor
final class LiveDeliveryController {
    private typealias Live = Activity<OrderActivity>
    private var current: Live?
    private var dismissedID: Int?
    private var expiry: Task<Void, Never>?
    private var observation: Task<Void, Never>?
    private var pending: Task<Void, Never>?
    private var desired: LiveDelivery?
    var onFallback: ((String?) -> Void)?

    // Serialise polls, manual refreshes, mode changes and delayed dismissal.
    func sync(_ delivery: LiveDelivery?, retry: Bool = false) {
        desired = delivery
        let preceding = pending
        pending = Task {
            await preceding?.value
            guard self.desired == delivery else { return }
            if retry {
                self.dismissedID = nil
                self.current = nil
            }
            await self.apply(delivery)
        }
    }

    func shutdown() async {
        sync(nil)
        await pending?.value
    }

    private func apply(_ delivery: LiveDelivery?) async {
        expiry?.cancel()
        observation?.cancel()
        let existing = Live.activities
        let matching = existing.first {
            $0.attributes.orderID == delivery?.id && ($0.activityState == .active || $0.activityState == .stale)
        }
        for activity in existing where activity.id != matching?.id {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        guard desired == delivery else { return }
        guard let delivery else {
            current = nil
            dismissedID = nil
            onFallback?(nil)
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            onFallback?("Live Activities выключены в macOS")
            return
        }
        let content = ActivityContent(state: delivery.status,
            staleDate: delivery.expires ?? Date().addingTimeInterval(100))
        let live: Live
        if let running = matching {
            live = running
            await running.update(content)
        } else {
            if current?.attributes.orderID == delivery.id && current?.activityState == .dismissed {
                dismissedID = delivery.id
            }
            current = nil
            guard dismissedID != delivery.id else {
                onFallback?("Карточка закрыта")
                return
            }
            guard delivery.expires == nil else {
                onFallback?(nil)
                return
            }
            do {
                live = try await start(delivery, content: content)
            } catch {
                guard desired == delivery else { return }
                dismissedID = delivery.id
                onFallback?("Не удалось запустить Live Activity")
                NSLog("LifemartBar: Live Activity start failed: %@", String(describing: error))
                return
            }
        }
        current = live
        onFallback?(nil)
        observation = Task { [weak self] in
            for await state in live.activityStateUpdates {
                guard !Task.isCancelled else { return }
                if state == .dismissed || state == .ended {
                    self?.dismissedID = delivery.id
                    self?.onFallback?("Карточка закрыта")
                    return
                }
            }
        }
        if let deadline = delivery.expires {
            expiry = Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
                guard !Task.isCancelled, self?.desired == delivery else { return }
                self?.sync(nil)
            }
        }
    }

    private func start(_ delivery: LiveDelivery, content: ActivityContent<DeliveryStatus>) async throws -> Live {
        let attributes = OrderActivity(orderID: delivery.id)
        do {
            return try Live.request(attributes: attributes, content: content)
        } catch ActivityAuthorizationError.visibility {
            // A menu-bar-only process needs a visible surface to initiate a Live Activity.
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 260, height: 60),
                                styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .floating
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            panel.ignoresMouseEvents = true
            let background = NSVisualEffectView(frame: panel.contentLayoutRect)
            background.state = .active
            background.material = .popover
            background.wantsLayer = true
            background.layer?.cornerRadius = 14
            background.layer?.masksToBounds = true
            let title = NSTextField(labelWithString: "Жизньмарт · " + delivery.status.phase.title)
            title.font = .systemFont(ofSize: 15, weight: .semibold)
            title.alignment = .center
            title.frame = NSRect(x: 8, y: 19, width: 244, height: 22)
            background.addSubview(title)
            panel.contentView = background
            if let screen = NSScreen.main?.visibleFrame {
                panel.setFrameTopLeftPoint(NSPoint(x: screen.maxX - 276, y: screen.maxY - 12))
            }
            panel.orderFrontRegardless()
            defer { panel.orderOut(nil) }
            try await Task.sleep(for: .milliseconds(550))
            guard desired == delivery else { throw CancellationError() }
            let live = try Live.request(attributes: attributes, content: content)
            NSLog("LifemartBar: Live Activity started with panel, app active=%d", NSApp.isActive)
            return live
        }
    }
}
#endif
