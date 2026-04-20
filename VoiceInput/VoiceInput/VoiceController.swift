import AVFoundation
import Cocoa

/// Manages Fn-key detection, audio recording, and transcription requests.
final class VoiceController {

    private weak var statusButton: NSStatusBarButton?
    private var eventTap: CFMachPort?
    private var recorder: AudioRecorder?
    private var isFnDown = false

    init(statusButton: NSStatusBarButton?) {
        self.statusButton = statusButton
    }

    // MARK: – Lifecycle

    func start() {
        installEventTap()
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
    }

    // MARK: – CGEventTap

    private func installEventTap() {
        // We need to listen to keyDown + keyUp for the Fn key (NX_SECONDARYFNMASK).
        // CGEventTap at .cgSessionEventTap catches events before they reach apps.
        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue)

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { proxy, type, event, refcon -> Unmanaged<CGEvent>? in
                let me = Unmanaged<VoiceController>.fromOpaque(refcon!).takeUnretainedValue()
                return me.handleEvent(proxy: proxy, type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            showAccessibilityAlert()
            return
        }

        self.eventTap = tap
        let src = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func handleEvent(proxy: CGEventTapProxy,
                             type: CGEventType,
                             event: CGEvent) -> Unmanaged<CGEvent>? {

        if type == .flagsChanged {
            let flags = event.flags
            // NX_SECONDARYFNMASK = 0x800000 — the Fn modifier bit
            let fnDown = flags.contains(.maskSecondaryFn)

            if fnDown && !isFnDown {
                isFnDown = true
                DispatchQueue.main.async { self.didPressFn() }
            } else if !fnDown && isFnDown {
                isFnDown = false
                DispatchQueue.main.async { self.didReleaseFn() }
            }
            // Don't swallow the event so Fn+keys still work normally
            return Unmanaged.passRetained(event)
        }

        return Unmanaged.passRetained(event)
    }

    // MARK: – Recording

    private func didPressFn() {
        setIcon(recording: true)
        recorder = AudioRecorder()
        recorder?.start()
    }

    private func didReleaseFn() {
        setIcon(recording: false)
        guard let rec = recorder else { return }
        recorder = nil
        rec.stop { [weak self] url in
            guard let url else { return }
            self?.transcribe(url: url)
        }
    }

    // MARK: – Transcription

    private func transcribe(url: URL) {
        guard let data = try? Data(contentsOf: url) else { return }

        var request = URLRequest(url: URL(string: "http://127.0.0.1:8765/transcribe")!)
        request.httpMethod = "POST"
        let boundary = "Boundary-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"audio\"; filename=\"audio.wav\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body

        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            guard let data, error == nil,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let text = json["text"] as? String,
                  !text.isEmpty else { return }
            DispatchQueue.main.async {
                self?.pasteText(text)
            }
        }.resume()

        try? FileManager.default.removeItem(at: url)
    }

    // MARK: – Paste

    private func pasteText(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)

        let src = CGEventSource(stateID: .hidSystemState)
        // Cmd+V
        let vKey: CGKeyCode = 9
        let down = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: true)
        let up   = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: false)
        down?.flags = .maskCommand
        up?.flags   = .maskCommand
        down?.post(tap: .cgAnnotatedSessionEventTap)
        up?.post(tap: .cgAnnotatedSessionEventTap)
    }

    // MARK: – UI helpers

    private func setIcon(recording: Bool) {
        let name = recording ? "mic.circle.fill" : "mic.circle"
        statusButton?.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    private func showAccessibilityAlert() {
        let alert = NSAlert()
        alert.messageText = "Accessibility Access Required"
        alert.informativeText = "VoiceInput needs Accessibility permission to intercept the Fn key.\n\nSystem Settings → Privacy & Security → Accessibility"
        alert.addButton(withTitle: "Open Settings")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
    }
}
