import AVFoundation
import Foundation

enum RecorderError: Error {
    case microphoneNotAuthorized(Int)
    case invalidInputFormat(String)
    case noConverter
}

final class AudioRecorder: NSObject {

    private var engine = AVAudioEngine()
    private var file: AVAudioFile?
    private var tempURL: URL?

    private static let targetFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 16000,
        channels: 1,
        interleaved: false
    )!

    func start() throws {
        let auth = AVCaptureDevice.authorizationStatus(for: .audio)
        guard auth == .authorized else { throw RecorderError.microphoneNotAuthorized(auth.rawValue) }

        let input = engine.inputNode
        let inputFmt = input.outputFormat(forBus: 0)
        // installTap raises an uncatchable NSException on a 0 Hz format.
        guard inputFmt.sampleRate > 0, inputFmt.channelCount > 0 else {
            throw RecorderError.invalidInputFormat("\(inputFmt)")
        }
        let outFmt = Self.targetFormat
        guard let converter = AVAudioConverter(from: inputFmt, to: outFmt) else { throw RecorderError.noConverter }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".wav")

        let fileSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        file = try AVAudioFile(forWriting: url, settings: fileSettings)
        tempURL = url

        input.installTap(onBus: 0, bufferSize: 4096, format: inputFmt) { [weak self] buffer, _ in
            guard let self else { return }
            let ratio = outFmt.sampleRate / inputFmt.sampleRate
            let outFrames = AVAudioFrameCount(Double(buffer.frameLength) * ratio)
            guard let out = AVAudioPCMBuffer(pcmFormat: outFmt, frameCapacity: outFrames) else { return }

            var inputConsumed = false
            var convError: NSError?
            converter.convert(to: out, error: &convError) { _, status in
                if inputConsumed {
                    status.pointee = .noDataNow
                    return nil
                }
                status.pointee = .haveData
                inputConsumed = true
                return buffer
            }
            if convError == nil {
                do { try self.file?.write(from: out) } catch { vlog("wav write failed: \(error)") }
            } else {
                vlog("convert failed: \(convError!)")
            }
        }

        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            file = nil
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        vlog("engine started rate=\(inputFmt.sampleRate) ch=\(inputFmt.channelCount)")
    }

    func stop(completion: @escaping (URL?) -> Void) {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        file = nil
        completion(tempURL)
    }
}
