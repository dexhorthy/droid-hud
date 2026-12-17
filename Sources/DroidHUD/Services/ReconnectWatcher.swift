#if os(macOS)
import AppKit
import Network

/// Calls `onChange` when the network comes back or the Mac wakes, so a HUD that failed while offline
/// refreshes at once instead of waiting out its backoff.
@MainActor
final class ReconnectWatcher {
    private let monitor = NWPathMonitor()
    private var wasSatisfied: Bool?
    private var wakeObserver: NSObjectProtocol?

    init(onChange: @escaping @MainActor () -> Void) {
        monitor.pathUpdateHandler = { [weak self] path in
            let satisfied = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                defer { self.wasSatisfied = satisfied }
                if satisfied && self.wasSatisfied == false { onChange() }
            }
        }
        monitor.start(queue: DispatchQueue(label: "DroidHUD.ReconnectWatcher"))
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                                         object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { onChange() }
        }
    }

    deinit {
        monitor.cancel()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }
}
#endif
