import Foundation

/// stderr is unbuffered; `vibe` redirects it to .vibe-app.log.
func vlog(_ message: String) {
    let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
    FileHandle.standardError.write(Data(line.utf8))
}
