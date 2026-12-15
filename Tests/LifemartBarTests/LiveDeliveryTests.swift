import Foundation
import Testing
@testable import LifemartBar

struct LiveDeliveryTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func order(_ stage: OrderStage, id: Int = 1, pickup: Bool = false) -> Order {
        Order(id: id, code: "test", stage: stage, statusText: "detail", createdAt: now,
              expectedAt: now.addingTimeInterval(300), storeName: "test", storeAddress: "",
              kind: pickup ? .pickup : .delivery(address: "test"), items: [], total: 0, paymentTitle: "")
    }

    @Test func idleDoesNotStartActivityForHistory() {
        var tracker = OrderTracking()
        #expect(tracker.apply(active: nil, recent: order(.delivered), now: now) == nil)
        #expect(!tracker.needsHistory)
        #expect(tracker.lastOrder?.stage == .delivered)
        #expect(LiveDelivery(tracker.order, finishedAt: tracker.finishedAt, now: now) == nil)
    }

    @Test func deliveryAndPickupUseDifferentSteps() {
        let delivery = order(.onTheWay).deliveryStatus
        #expect(delivery.steps.count == 4)
        #expect(delivery.step == 2)
        let pickup = order(.readyForPickup, pickup: true).deliveryStatus
        #expect(pickup.step == 2)
        #expect(!pickup.steps.contains(.onTheWay))
        #expect(pickup.phase.title == "Можно забирать")
        #expect(pickup.eta == nil)
        #expect(order(.other("test")).deliveryStatus.step == nil)
    }

    @Test func countdownNeverGoesNegative() {
        let state = order(.accepted).deliveryStatus
        #expect(state.countdown(at: now) == now...now.addingTimeInterval(300))
        #expect(state.countdown(at: now.addingTimeInterval(300)) == nil)
        #expect(state.countdown(at: now.addingTimeInterval(301)) == nil)
        #expect(order(.delivered).deliveryStatus.countdown(at: now) == nil)
        let noTime = DeliveryStatus(phase: .accepted, pickup: false, eta: nil)
        #expect(noTime.countdown(at: now) == nil)
    }

    @Test func completionRequiresSameOrderInHistory() {
        for recent in [nil, order(.delivered, id: 2), order(.other("cancelled"))] {
            var tracker = OrderTracking()
            _ = tracker.apply(active: order(.onTheWay), recent: nil, now: now)
            #expect(tracker.apply(active: nil, recent: recent, now: now) == nil)
            #expect(tracker.order == nil)
            #expect(tracker.finishedAt == nil)
        }
    }

    @Test func finalMinuteIsIndependentOfClassicMenu() throws {
        var tracker = OrderTracking()
        _ = tracker.apply(active: order(.onTheWay), recent: nil, now: now)
        let final = tracker.apply(active: nil, recent: order(.delivered), now: now)
        let live = try #require(LiveDelivery(final, finishedAt: tracker.finishedAt, now: now))
        #expect(live.status.phase.title == "Приятного аппетита!")
        #expect(live.expires == now.addingTimeInterval(60))
        #expect(tracker.apply(active: order(.delivered), recent: nil, now: now.addingTimeInterval(59)) == nil)
        #expect(tracker.finishedAt == now)
        #expect(LiveDelivery(tracker.order, finishedAt: tracker.finishedAt, now: now.addingTimeInterval(60)) == nil)
        _ = tracker.apply(active: nil, recent: nil, now: now.addingTimeInterval(61))
        #expect(tracker.order?.stage == .delivered)
        _ = tracker.apply(active: nil, recent: nil, now: now.addingTimeInterval(900))
        #expect(tracker.order == nil)
        #expect(tracker.lastOrder?.stage == .delivered)
    }

    @Test func replacementDoesNotInheritPreviousDeadline() {
        var tracker = OrderTracking()
        _ = tracker.apply(active: order(.delivered), recent: nil, now: now)
        let other = order(.accepted, id: 2)
        #expect(tracker.apply(active: other, recent: nil, now: now) == other)
        #expect(tracker.finishedAt == nil)
        #expect(tracker.apply(active: other, recent: nil, now: now.addingTimeInterval(30)) == nil)
        #expect(tracker.statusChangedAt == now)
    }

    @Test func widgetPayloadOnlyContainsDisplayFields() throws {
        let data = try JSONEncoder().encode(order(.onTheWay).deliveryStatus)
        let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(fields.keys) == ["phase", "pickup", "eta"])
    }
}
