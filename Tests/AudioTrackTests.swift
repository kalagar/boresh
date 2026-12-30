import AVFoundation
import XCTest

@testable import Boresh

final class AudioTrackTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "boresh-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    /// Two seconds of a tone at the given loudness.
    private func tone(_ name: String, _ loudness: Float) throws -> URL {
        let url = root.appending(path: name)
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 88200))
        buffer.frameLength = 88200
        for i in 0..<88200 { buffer.floatChannelData![0][i] = loudness * sin(Float(i) * 0.05) }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
        return url
    }

    /// Two seconds of black video.
    private func black() async throws -> URL {
        let url = root.appending(path: "black.mov")
        let writer = try AVAssetWriter(url: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        var pixels: CVPixelBuffer?
        CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32ARGB, nil, &pixels)
        for frame in 0...20 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(10)) }
            adaptor.append(try XCTUnwrap(pixels), withPresentationTime: CMTime(value: Int64(frame), timescale: 10))
        }
        input.markAsFinished()
        await writer.finishWriting()
        return url
    }

    /// A video with a silent first track and a loud second one.
    private func twoTracks() async throws -> URL {
        let output = root.appending(path: "dubbed.mov")
        let movie = AVMutableMovie()
        movie.defaultMediaDataStorage = AVMediaDataStorage(url: output)
        let sources: [(URL, AVMediaType)] = [(try await black(), .video), (try tone("a.caf", 0), .audio),
                                             (try tone("b.caf", 0.8), .audio)]
        for (url, type) in sources {
            let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            let source = try await asset.loadTracks(withMediaType: type)[0]
            let track = try XCTUnwrap(movie.addMutableTrack(withMediaType: type, copySettingsFrom: nil))
            try track.insertTimeRange(try await source.load(.timeRange), of: source, at: .zero, copySampleData: true)
        }
        try movie.writeHeader(to: output, fileType: .mov, options: .addMovieHeaderToDestination)
        return output
    }

    private func loudest(_ video: URL) async throws -> Int {
        let asset = AVURLAsset(url: video)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(tracks.count, 1)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: tracks[0], outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        reader.add(output)
        reader.startReading()
        var peak = 0
        while let sample = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(sample) {
            let data = try block.dataBytes()
            data.withUnsafeBytes { bytes in
                for value in bytes.bindMemory(to: Int16.self) { peak = max(peak, abs(Int(value))) }
            }
        }
        return peak
    }

    func testExportUsesTheChosenTrack() async throws {
        let video = try await twoTracks()
        let tracks = await AudioTrack.list(of: video)
        XCTAssertEqual(tracks.map(\.name), ["Track 1", "Track 2"])
        for (track, loud) in zip(tracks, [false, true]) {
            let output = root.appending(path: "short-\(track.id).mp4")
            try await VerticalExport.export(source: video, start: 0, end: 1.5, audioTrack: track.id, to: output)
            let peak = try await loudest(output)
            XCTAssertEqual(peak > 10000, loud, "\(track.name): \(peak)")
        }
    }
}
