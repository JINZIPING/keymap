import AppKit
import Foundation
import IOKit

/// Reports events after which the HID key mapping may need re-applying: a HID
/// device being attached (newly plugged keyboards may not inherit the mapping) and
/// the system waking from sleep. Bursts are coalesced into a single callback.
@MainActor
final class DeviceMonitor {
    private static let debounce: TimeInterval = 1.0
    private let onChange: @MainActor (String) -> Void
    private var notificationPort: IONotificationPortRef?
    private var iterator: io_iterator_t = 0
    private var wakeObserver: NSObjectProtocol?
    private var pending: Timer?

    init(onChange: @escaping @MainActor (String) -> Void) {
        self.onChange = onChange
    }

    func start() {
        guard notificationPort == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notificationPort = port
        CFRunLoopAddSource(
            CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(port).takeUnretainedValue(), .defaultMode)

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let result = IOServiceAddMatchingNotification(
            port, kIOFirstMatchNotification, IOServiceMatching(kIOHIDDeviceKey),
            { refcon, iterator in
                DeviceMonitor.drain(iterator)
                guard let refcon else { return }
                let monitor = Unmanaged<DeviceMonitor>.fromOpaque(refcon).takeUnretainedValue()
                MainActor.assumeIsolated { monitor.schedule("HID device attached") }
            },
            refcon, &iterator)
        if result == KERN_SUCCESS {
            // The iterator must be drained once to arm the notification. These are
            // the devices already present, so they do not count as changes.
            Self.drain(iterator)
        } else {
            Log.warn("could not watch for HID devices (kern_return \(result))")
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.schedule("system woke from sleep") }
        }
    }

    private func schedule(_ reason: String) {
        pending?.invalidate()
        pending = Timer.scheduledTimer(withTimeInterval: Self.debounce, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pending = nil
                self.onChange(reason)
            }
        }
    }

    nonisolated private static func drain(_ iterator: io_iterator_t) {
        var service = IOIteratorNext(iterator)
        while service != 0 {
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
    }
}
