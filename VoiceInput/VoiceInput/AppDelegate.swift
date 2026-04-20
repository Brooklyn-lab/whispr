import Cocoa

class AppDelegate: NSObject, NSApplicationDelegate {

    var statusItem: NSStatusItem?
    var voiceController: VoiceController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu bar only — no dock icon (set in Info.plist LSUIElement=YES)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = statusItem?.button {
            btn.image = NSImage(systemSymbolName: "mic.circle", accessibilityDescription: "Voice Input")
        }

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Voice Input", action: nil, keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem?.menu = menu

        voiceController = VoiceController(statusButton: statusItem?.button)
        voiceController?.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        voiceController?.stop()
    }
}
