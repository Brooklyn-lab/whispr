import AVFoundation
import Foundation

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

    func start() {
        let input = engine.inputNode
        let inputFmt = input.outputFormat(forBus: 0)

        tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".wav")

        guard let url = tempURL else { return }

        let fileSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        guard let audioFile = try? AVAudioFile(forWriting: url, settings: fileSettings) else { return }
        file = audioFile

        let outFmt = Self.targetFormat
        guard let converter = AVAudioConverter(from: inputFmt, to: outFmt) else { return }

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
                try? self.file?.write(from: out)
            }
        }

        try? engine.start()
    }

    func stop(completion: @escaping (URL?) -> Void) {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        file = nil
        completion(tempURL)
    }
}
