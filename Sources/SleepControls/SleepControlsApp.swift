import AppKit
import Foundation

@main
@MainActor
final class SleepControlsAppDelegate: NSObject, NSApplicationDelegate {
    private var viewModel: SleepControlsViewModel?
    private var windowController: DesktopWidgetWindowController?
    private var menuBarController: MenuBarController?
    private var signalSources: [DispatchSourceSignal] = []

    static func main() {
        let app = NSApplication.shared
        let delegate = SleepControlsAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Prevent duplicate desktop widgets if launched twice.
        if let bundleID = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if !others.isEmpty {
                NSApp.terminate(nil)
                return
            }
        }

        let vm = SleepControlsViewModel()
        let windowCtrl = DesktopWidgetWindowController(viewModel: vm)
        let menuCtrl = MenuBarController(viewModel: vm, windowController: windowCtrl)

        self.viewModel = vm
        self.windowController = windowCtrl
        self.menuBarController = menuCtrl

        installSignalHandlers()
        windowCtrl.show()
    }

    func applicationWillTerminate(_ notification: Notification) {
        windowController?.cleanup()
        viewModel?.cleanupBeforeQuit()
    }

    private func installSignalHandlers() {
        for sig in [SIGINT, SIGTERM] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler {
                NSApp.terminate(nil)
            }
            source.resume()
            signalSources.append(source)
        }
    }
}
