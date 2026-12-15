import Foundation

// The extension needs no credentials, address, or basket.
struct DeliveryStatus: Codable, Hashable {
    enum Phase: String, Codable {
        case accepted, assembled, onTheWay, ready, delivered, unknown

        var title: String {
            switch self {
            case .accepted: "Принят"
            case .assembled: "Собран"
            case .onTheWay: "Везут"
            case .ready: "Можно забирать"
            case .delivered: "Приятного аппетита!"
            case .unknown: "В работе"
            }
        }

        var symbol: String {
            switch self {
            case .accepted, .unknown: "clock"
            case .assembled: "shippingbox.fill"
            case .onTheWay: "scooter"
            case .ready: "bag.fill"
            case .delivered: "checkmark.circle.fill"
            }
        }
    }

    let phase: Phase
    let pickup: Bool
    let eta: Date?

    var steps: [Phase] {
        pickup ? [.accepted, .assembled, .ready] : [.accepted, .assembled, .onTheWay, .delivered]
    }

    var step: Int? { steps.firstIndex(of: phase) }

    func countdown(at now: Date) -> ClosedRange<Date>? {
        guard let eta, eta > now, phase != .ready, phase != .delivered else { return nil }
        return now...eta
    }
}

#if LIVE_ACTIVITIES
import ActivityKit

@available(macOS 27.3, *)
struct OrderActivity: ActivityAttributes {
    typealias ContentState = DeliveryStatus
    let orderID: Int
}
#endif
