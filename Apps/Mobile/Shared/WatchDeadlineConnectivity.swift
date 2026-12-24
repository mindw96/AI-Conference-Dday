#if os(iOS) || os(watchOS)
import Combine
import Foundation
import OSLog
import os
import WatchConnectivity
import WidgetKit

@MainActor
final class WatchDeadlineConnectivity: NSObject, ObservableObject {
    static let shared = WatchDeadlineConnectivity()
    private static let payloadKey = "deadlineStateV1"
    private let store = WatchDeadlineStore()
    private let defaults = UserDefaults(suiteName: DdayAppGroup.identifier)
    private let logger = Logger(subsystem: "dev.mindw.DdayMobile", category: "WatchSync")
    private nonisolated let pendingReceipts = OSAllocatedUnfairLock(initialState: 0)
    private var activationStarted: ContinuousClock.Instant?
    #if os(watchOS)
    private var requestingCurrentState = false
    #endif
    @Published private(set) var state: WatchDeadlineState?
    @Published private(set) var receivedAt: Date?

    private override init() {
        super.init()
        state = store.load()
        receivedAt = defaults?.object(forKey: "watchDeadlineReceivedAt") as? Date
    }

    func activate() {
        // A publish and a scene activation can arrive before WCSession calls its delegate.
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.delegate == nil { session.delegate = self }
        switch session.activationState {
        case .notActivated:
            // A missing callback must not block a future foreground refresh indefinitely.
            if let activationStarted, activationStarted.duration(to: .now) < .seconds(60) { return }
            activationStarted = .now
            logger.notice("Starting WatchConnectivity activation")
            session.activate()
        case .activated:
            activationStarted = nil
            sessionReady()
        case .inactive:
            // iOS is switching Watches. Wait for sessionDidDeactivate before reactivating.
            return
        @unknown default:
            return
        }
    }

    #if os(iOS)
    func publish(
        snapshot: MobileWidgetDeadlineSnapshot?, secondarySnapshot: MobileWidgetDeadlineSnapshot? = nil,
        usesKorean: Bool
    ) {
        do {
            if let changed = try store.prepare(
                snapshot: snapshot, secondarySnapshot: secondarySnapshot, usesKorean: usesKorean
            ) {
                state = changed
                logger.notice("Prepared Watch revision \(changed.revision, privacy: .public)")
            }
            activate()
        } catch {
            logger.error("Could not save Watch deadline: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func sendCurrentState(forceContext: Bool = false) {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        logger.info("Watch paired=\(session.isPaired, privacy: .public), installed=\(session.isWatchAppInstalled, privacy: .public)")
        guard session.isPaired, session.isWatchAppInstalled, let state else { return }
        do {
            let data = try state.encoded()
            if forceContext || session.applicationContext[Self.payloadKey] as? Data != data {
                try session.updateApplicationContext([Self.payloadKey: data])
                logger.notice("Queued Watch context revision \(state.revision, privacy: .public)")
            }
            // Simulator does not support current-complication transfers.
            #if !targetEnvironment(simulator)
            if (defaults?.object(forKey: "watchLastComplicationRevision") as? NSNumber)?.int64Value != state.revision,
               session.isComplicationEnabled,
               session.remainingComplicationUserInfoTransfers > 0 {
                session.transferCurrentComplicationUserInfo([Self.payloadKey: data])
                defaults?.set(state.revision, forKey: "watchLastComplicationRevision")
                logger.notice("Queued complication revision \(state.revision, privacy: .public)")
            }
            #endif
        } catch {
            logger.error("Could not queue Watch deadline: \(error.localizedDescription, privacy: .public)")
        }
    }
    #endif

    private func sessionReady() {
        #if os(iOS)
        sendCurrentState()
        #else
        receive(WCSession.default.receivedApplicationContext[Self.payloadKey] as? Data)
        requestCurrentState()
        #endif
    }

    private func receive(_ data: Data?) {
        #if os(watchOS)
        guard let data else { return }
        do {
            let incoming = try WatchDeadlineState.decode(data)
            guard try store.save(incoming) else { return }
            state = incoming
            receivedAt = Date()
            defaults?.set(receivedAt, forKey: "watchDeadlineReceivedAt")
            logger.notice("Saved Watch revision \(incoming.revision, privacy: .public)")
            WidgetCenter.shared.reloadTimelines(ofKind: WatchDeadlineState.widgetKind)
            if #available(watchOS 26.0, *) {
                WidgetCenter.shared.invalidateRelevance(ofKind: WatchDeadlineState.widgetKind)
            }
        } catch {
            logger.error("Rejected invalid Watch deadline: \(error.localizedDescription, privacy: .public)")
        }
        #endif
    }

    #if os(watchOS)
    private func requestCurrentState() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable, !requestingCurrentState else { return }
        requestingCurrentState = true
        // A newly installed Watch app may have missed the phone's earlier context update.
        logger.info("Requesting latest Watch state from iPhone")
        session.sendMessage(["requestDeadlineStateV1": true], replyHandler: { @Sendable reply in
            let data = reply["deadlineStateV1"] as? Data
            Task { @MainActor in
                self.receive(data)
                self.requestingCurrentState = false
            }
        }, errorHandler: { @Sendable error in
            // The persisted application context remains the offline delivery path.
            let code = (error as NSError).code
            Task { @MainActor in
                self.requestingCurrentState = false
                self.logger.info("Watch request failed with code \(code, privacy: .public)")
            }
        })
    }

    func handleBackgroundTransfer() async {
        activate()
        // Keep the background task alive while WatchConnectivity drains its queue.
        for _ in 0..<100 {
            if WCSession.default.activationState == .activated && !WCSession.default.hasContentPending &&
                pendingReceipts.withLock({ $0 == 0 }) && !requestingCurrentState {
                receive(WCSession.default.receivedApplicationContext[Self.payloadKey] as? Data)
                return
            }
            do { try await Task.sleep(for: .milliseconds(200)) }
            catch { return }
        }
        logger.notice("Watch connectivity background processing reached its time limit")
    }
    #endif
}

extension WatchDeadlineConnectivity: WCSessionDelegate {
    private nonisolated func enqueue(_ data: Data?) {
        guard let data else { return }
        pendingReceipts.withLock { $0 += 1 }
        Task { @MainActor in
            self.receive(data)
            self.pendingReceipts.withLock { $0 -= 1 }
        }
    }

    nonisolated func session(
        _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        let succeeded = activationState == .activated && error == nil
        let errorCode = (error as NSError?)?.code ?? 0
        Task { @MainActor in
            self.activationStarted = nil
            guard succeeded else {
                self.logger.error("WatchConnectivity activation failed with code \(errorCode, privacy: .public)")
                return
            }
            self.logger.notice("WatchConnectivity activation completed")
            self.sessionReady()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let data = applicationContext["deadlineStateV1"] as? Data
        enqueue(data)
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        let data = userInfo["deadlineStateV1"] as? Data
        enqueue(data)
    }

    #if os(iOS)
    nonisolated func session(
        _ session: WCSession, didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        guard message["requestDeadlineStateV1"] as? Bool == true,
              let current = WatchDeadlineStore().load(),
              let data = try? current.encoded() else {
            replyHandler([:])
            return
        }
        replyHandler(["deadlineStateV1": data])
        logger.notice("Replied with Watch revision \(current.revision, privacy: .public)")
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        Task { @MainActor in
            self.activationStarted = nil
            self.activate()
        }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.sendCurrentState(forceContext: true) }
    }
    #else
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.requestCurrentState() }
    }
    #endif
}
#endif
