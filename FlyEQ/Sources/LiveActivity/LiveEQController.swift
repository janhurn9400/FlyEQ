#if os(iOS)
import ActivityKit
import Foundation
import Observation
import RaceKit
import SwiftUI
import UIKit
import WidgetKit

/// Keeps the Live Activity (Dynamic Island, lock screen) and the widgets in step with the app, and carries out
/// their buttons. Switching only picks one of the user's custom EQs: `AppModel.applyCustom`, the same path as
/// tapping it in the list, so nothing new is sent to the buds.
@MainActor
final class LiveEQController {
    static let shared = LiveEQController()
    static let enabledKey = "liveActivity.enabled"

    private weak var model: AppModel?
    private var lastState: LiveEQState?
    private var lastWidgetState: LiveEQState?

    var enabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

    /// Live Activities can be off for the app in Settings (or unsupported, e.g. on the Mac).
    var available: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    func attach(_ model: AppModel) {
        self.model = model
        LiveEQBridge.handler = { [weak self] command in await self?.perform(command) }
        observe()
    }

    /// The toggle in the settings: starts or ends the activity right away.
    func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
        lastState = nil
        sync()
    }

    /// Called when the app comes to the foreground: an activity iOS ended (after 8 hours) is started again.
    func appBecameActive() {
        lastState = nil
        sync()
    }

    // MARK: State

    private func observe() {
        guard let model else { return }
        withObservationTracking {
            _ = Self.state(of: model)
        } onChange: {
            Task { @MainActor [weak self] in
                self?.sync()
                self?.observe()
            }
        }
        sync()
    }

    nonisolated private static let samples: [Double] = (0..<LiveEQState.curvePoints).map {
        20 * pow(1000, Double($0) / Double(LiveEQState.curvePoints - 1))
    }

    private static func state(of model: AppModel) -> LiveEQState {
        var s = LiveEQState()
        let all = model.customEQs
        s.total = all.count
        let active = model.eqChoice.flatMap { if case .custom(let id) = $0 { id } else { nil } }
        let index = active.flatMap { id in all.firstIndex { $0.id == id } } ?? 0
        // A window of at most four EQs that contains the active one.
        let start = max(0, min(index - 1, all.count - LiveEQState.maxItems))
        s.items = all.dropFirst(start).prefix(LiveEQState.maxItems).map {
            LiveEQItem(id: $0.id.uuidString, name: $0.name)
        }
        if let active, let eq = model.customEQ(active) {
            s.activeID = active.uuidString
            s.activeIndexInAll = all.firstIndex { $0.id == active }
            s.activeName = eq.name
            s.curve = AirohaPEQ.responseDB(eq.bands, at: samples).map { Float(($0 * 10).rounded() / 10) }
        } else if case .preset(let p) = model.eqChoice {
            s.activeName = model.presetName(p)
        }
        s.connected = model.isReady
        s.deviceName = model.isReady ? model.deviceName : nil
        if let b = model.session.battery {
            s.left = b.left.percent
            s.right = b.right.percent
            s.caseLevel = b.caseLevel.percent
            s.charging = b.left.charging || b.right.charging
        }
        return s
    }

    private func sync() {
        guard let model else { return }
        let state = Self.state(of: model)

        if state != lastWidgetState {
            lastWidgetState = state
            LiveEQStore.save(state)
            WidgetCenter.shared.reloadAllTimelines()
        }

        guard state != lastState else { return }
        lastState = state
        let content = ActivityContent(state: state, staleDate: nil)

        if enabled, available, !model.customEQs.isEmpty {
            if !Activity<FlyEQActivityAttributes>.activities.isEmpty {
                Task { await Self.update(content) }
            } else if UIApplication.shared.applicationState == .active {
                // Can only be started from the foreground.
                _ = try? Activity.request(attributes: FlyEQActivityAttributes(), content: content)
            }
        } else {
            Task { await Self.endAll() }
        }
    }

    /// Updates the activity (and ends any duplicate). Nonisolated: `Activity` is not Sendable, so it is looked
    /// up where it is used.
    nonisolated private static func update(_ content: ActivityContent<LiveEQState>) async {
        let all = Activity<FlyEQActivityAttributes>.activities
        for (i, activity) in all.enumerated() {
            if i == 0 { await activity.update(content) } else { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    nonisolated private static func endAll() async {
        for activity in Activity<FlyEQActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    // MARK: Buttons

    private func perform(_ command: LiveEQCommand) async {
        guard let model, !model.customEQs.isEmpty else { return }
        let all = model.customEQs
        let id: UUID?
        switch command {
        case .select(let s):
            id = UUID(uuidString: s)
        case .step(let offset):
            let active = model.eqChoice.flatMap { if case .custom(let id) = $0 { id } else { nil } }
            let i = active.flatMap { a in all.firstIndex { $0.id == a } }
            let next = i.map { (($0 + offset) % all.count + all.count) % all.count } ?? (offset >= 0 ? 0 : all.count - 1)
            id = all[next].id
        }
        guard let id, model.customEQ(id) != nil else { return }
        model.applyCustom(id)
        // The widgets and the Live Activity show the new EQ right away: the intent returns now and iOS redraws them.
        sync()
        finishInBackground(model)
    }

    /// Keeps the app awake until the curve is out (or the connection is back and `connected()` has re-sent it),
    /// without holding up the intent: a background task gives up to about 30 seconds.
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    private func finishInBackground(_ model: AppModel) {
        guard backgroundTask == .invalid else { return }  // already waiting; the latest curve is queued anyway
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "FlyEQ.applyEQ") { [weak self] in
            self?.endBackgroundTask()
        }
        Task { @MainActor [weak self] in
            for _ in 0..<150 {  // at most ~22 s
                if model.isReady, !model.isSendingCustom { break }
                try? await Task.sleep(for: .milliseconds(150))
            }
            self?.endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
#endif
