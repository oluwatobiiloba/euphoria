import EuphoriaKit
import Foundation
import IOKit.ps

/// Whether the Mac has power to spare. macOS says when that changes, so nothing has to ask.
@MainActor
final class PowerWatch {
    /// On its battery, in Low Power Mode, or hot.
    private(set) var savesPower = PowerWatch.shouldSave
    /// In Low Power Mode, which asks for more: what moves fast stands still.
    private(set) var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    private var observers: [any NSObjectProtocol] = []

    init(changed: @escaping @MainActor () -> Void) {
        let check: @MainActor @Sendable () -> Void = { [weak self] in
            guard let self, Self.shouldSave != savesPower || ProcessInfo.processInfo.isLowPowerModeEnabled != isLowPower else { return }
            savesPower = Self.shouldSave
            isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            changed()
        }
        observeSystemNotification(kIOPSNotifyPowerSource, check)
        _ = ProcessInfo.processInfo.thermalState // macOS only tells about changes to those who have asked before
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated(check) })
        }
    }

    private static var shouldSave: Bool {
        let mac = ProcessInfo.processInfo
        if mac.isLowPowerModeEnabled || mac.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue { return true }
        let source = IOPSCopyPowerSourcesInfo().map { IOPSGetProvidingPowerSourceType($0.takeRetainedValue())?.takeUnretainedValue() as String? }
        return source == kIOPMBatteryPowerKey
    }
}
