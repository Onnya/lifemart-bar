import Foundation
import Combine

/// Polls lifemart.ru for the current order and tracks how its status changes.
@MainActor
final class OrderStore: ObservableObject {
    enum Problem: Equatable {
        case needsCredentials
        case unauthorized
        case offline
        case serverError(Int)
        case unreadable
    }

    @Published private var tracking = OrderTracking()
    var order: Order? { tracking.order }
    var lastOrder: Order? { tracking.lastOrder }
    var statusChangedAt: Date? { tracking.statusChangedAt }
    @Published private(set) var problem: Problem?
    @Published private(set) var now = Date()

    private var api: LifemartAPI?
    private var refreshing = false
    private var credentialsVersion = 0
    private var loadedOnce = false
    private var poller: Task<Void, Never>?
    let notifier = Notifier()

    static var supportsLive: Bool {
        #if LIVE_ACTIVITIES
        if #available(macOS 27.3, *) {
            return Bundle.main.object(forInfoDictionaryKey: "NSSupportsLiveActivities") as? Bool == true
        }
        #endif
        return false
    }

    @Published var useLive = supportsLive && (UserDefaults.standard.object(forKey: "useLive") as? Bool ?? true) {
        didSet {
            UserDefaults.standard.set(useLive, forKey: "useLive")
            updateActivity(retry: true)
        }
    }
    @Published private(set) var liveProblem: String?
    private var syncActivity: ((LiveDelivery?, Bool) -> Void)?
    private var stopActivity: (() async -> Void)?
    private var stopping = false

    var showMenuBar: Bool {
        !useLive || problem == .needsCredentials || problem == .unauthorized ||
            (order != nil && liveProblem != nil)
    }

    init() {
        #if LIVE_ACTIVITIES
        if #available(macOS 27.3, *), Self.supportsLive {
            let controller = LiveDeliveryController()
            controller.onFallback = { [weak self] in self?.liveProblem = $0 }
            syncActivity = { controller.sync($0, retry: $1) }
            stopActivity = { await controller.shutdown() }
        }
        #endif
        poller = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                let active = self.order.map { !$0.stage.isFinal } ?? false
                try? await Task.sleep(for: .seconds(active ? 30 : 60))
            }
        }
    }

    func updateActivity(retry: Bool = false) {
        guard !stopping else { return }
        let canShow = useLive && problem != .unauthorized && problem != .needsCredentials
        let delivery = canShow ? LiveDelivery(order, finishedAt: tracking.finishedAt, now: Date()) : nil
        syncActivity?(delivery, retry)
    }

    func shutdown() async {
        stopping = true
        poller?.cancel()
        await stopActivity?()
    }

    var symbol: String {
        if problem == .unauthorized { return "exclamationmark.triangle" }
        return order?.stage.symbol ?? "fork.knife"
    }

    func refresh() async {
        guard !refreshing, !stopping else { return }
        refreshing = true
        let version = credentialsVersion
        defer {
            refreshing = false
            if version != credentialsVersion { Task { await refresh() } }
        }
        guard problem != .needsCredentials else { return }
        if api == nil, let token = Credentials.token, let key = Credentials.apiKey {
            api = LifemartAPI(token: token, apiKey: key)
        }
        guard let api else {
            problem = .needsCredentials
            tracking = OrderTracking()
            updateActivity()
            return
        }
        do {
            let active = try await api.activeOrders().max { $0.createdAt < $1.createdAt }
            var recent: Order?
            if active == nil, tracking.needsHistory {
                recent = try await api.lastOrder()
            }
            guard !stopping, version == credentialsVersion else { return }
            now = Date()
            let changed = tracking.apply(active: active, recent: recent, now: now)
            if let changed, loadedOnce { notifier.post(changed) }
            problem = nil
            updateActivity()
        } catch LifemartAPI.Failure.unauthorized {
            problem = .unauthorized
            syncActivity?(nil, false)
        } catch LifemartAPI.Failure.badResponse(let status) {
            NSLog("LifemartBar: HTTP %d", status)
            problem = .serverError(status)
        } catch is DecodingError {
            NSLog("LifemartBar: unreadable response")
            problem = .unreadable
        } catch {
            NSLog("LifemartBar: request failed: %@", String(describing: error))
            problem = .offline
        }
        loadedOnce = true
    }

    func saveCredentials(token: String, apiKey: String) {
        credentialsVersion += 1
        api = nil
        tracking = OrderTracking()
        problem = nil
        updateActivity()
        Credentials.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        Credentials.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { await refresh() }
    }
}
