import AVFoundation
import Cocoa

/// Manages Fn-key detection, audio recording, and transcription requests.
final class VoiceController {

    private weak var statusButton: NSStatusBarButton?
    private var eventTap: CFMachPort?
    private var recorder: AudioRecorder?
    private var isFnDown = false
    private var pressedAt: TimeInterval = 0
    private var finishing: (recorder: AudioRecorder, work: DispatchWorkItem)?

    /// Audio arrives in ~0.1 s buffers, so stopping at once cuts off the last word.
    private static let tailDuration: TimeInterval = 0.2
    /// Shorter presses are accidental, and Whisper tends to invent text for silence.
    private static let minimumPress: TimeInterval = 0.3

    init(statusButton: NSStatusBarButton?) {
        self.statusButton = statusButton
    }

    // MARK: – Lifecycle

    func start() {
        // Each request registers the app in the matching Privacy & Security list.
        let listen = CGPreflightListenEventAccess() || CGRequestListenEventAccess()
        let post = CGPreflightPostEventAccess() || CGRequestPostEventAccess()
        vlog("start bundle=\(Bundle.main.bundleIdentifier ?? "none") listen=\(listen) post=\(post) mic=\(AVCaptureDevice.authorizationStatus(for: .audio).rawValue)")
        AVCaptureDevice.requestAccess(for: .audio) { vlog("mic granted=\($0)") }

        // tapCreate can return a tap that never receives events, so check access explicitly.
        guard listen else {
            vlog("no Input Monitoring access: grant it, then restart vibe")
            showPermissionAlert()
            return
        }
        installEventTap()
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
    }

    // MARK: – CGEventTap

    private func installEventTap() {
        // Fn only produces flagsChanged. Events are never modified, so listen-only is
        // enough: it needs Input Monitoring, not Accessibility.
        let mask: CGEventMask = 1 << CGEventType.flagsChanged.rawValue

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { proxy, type, event, refcon -> Unmanaged<CGEvent>? in
                let me = Unmanaged<VoiceController>.fromOpaque(refcon!).takeUnretainedValue()
                return me.handleEvent(proxy: proxy, type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            vlog("tapCreate failed")
            showPermissionAlert()
            return
        }

        self.eventTap = tap
        let src = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        vlog("event tap installed")
    }

    private func handleEvent(proxy: CGEventTapProxy,
                             type: CGEventType,
                             event: CGEvent) -> Unmanaged<CGEvent>? {

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            vlog("tap disabled (\(type.rawValue)), re-enabling")
            if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
        } else if type == .flagsChanged {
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
        }

        return Unmanaged.passUnretained(event)
    }

    // MARK: – Recording

    private func didPressFn() {
        vlog("fnDown")
        if let (recorder, work) = finishing {
            work.cancel()
            finish(recorder)
        }
        pressedAt = ProcessInfo.processInfo.systemUptime
        let rec = AudioRecorder()
        do {
            try rec.start()
            recorder = rec
            setIcon(recording: true)
        } catch {
            vlog("record failed: \(error)")
        }
    }

    private func didReleaseFn() {
        vlog("fnUp")
        setIcon(recording: false)
        guard let rec = recorder else { return }
        recorder = nil

        guard ProcessInfo.processInfo.systemUptime - pressedAt >= Self.minimumPress else {
            vlog("press too short, ignored")
            rec.stop { url in
                if let url { try? FileManager.default.removeItem(at: url) }
            }
            return
        }
        let work = DispatchWorkItem { [weak self] in self?.finish(rec) }
        finishing = (rec, work)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.tailDuration, execute: work)
    }

    private func finish(_ rec: AudioRecorder) {
        finishing = nil
        rec.stop { [weak self] url in
            guard let url else { return }
            self?.transcribe(url: url)
        }
    }

    // MARK: – Transcription

    private func transcribe(url: URL) {
        defer { try? FileManager.default.removeItem(at: url) }
        guard let data = try? Data(contentsOf: url) else {
            vlog("cannot read \(url.path)")
            return
        }
        vlog("wav bytes=\(data.count)")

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

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            vlog("http status=\(status) error=\(error?.localizedDescription ?? "none")")
            guard let data, error == nil,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let text = json["text"] as? String,
                  !text.isEmpty else {
                vlog("no text in response")
                return
            }
            DispatchQueue.main.async {
                self?.pasteText(text)
            }
        }.resume()
    }

    // MARK: – Paste

    private func pasteText(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)

        // Only a hint: macOS 27.3 reports false when access is limited to chosen apps,
        // even though events still reach them. If blocked, the text stays on the clipboard.
        vlog("paste chars=\(text.count) post=\(CGPreflightPostEventAccess())")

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

    private func showPermissionAlert() {
        let alert = NSAlert()
        alert.messageText = "Input Monitoring Access Required"
        alert.informativeText = "VoiceInput needs Input Monitoring to detect the Fn key.\n\nSystem Settings → Privacy & Security → Input Monitoring\n\nRestart vibe after granting it."
        alert.addButton(withTitle: "Open Settings")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
        }
    }
}
