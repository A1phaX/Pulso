import AVFoundation
import CoreImage
import Foundation

/// Hardware H.264 encoding, shared by clips from recordings and videos made from scratch.
final class FrameWriter {
    let width: Int, height: Int, fps: Int
    private let writer: AVAssetWriter, input: AVAssetWriterInput, adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let space = CGColorSpace(name: CGColorSpace.itur_709)!
    private(set) var frames = 0

    init(_ url: URL, width W: Int, height H: Int, fps: Int, bitrate: Int) throws {
        width = W; height = H; self.fps = fps
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitrate, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel, AVVideoMaxKeyFrameIntervalKey: fps * 2, AVVideoExpectedSourceFrameRateKey: fps],
        ])
        input.expectsMediaDataInRealTime = false
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H, kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? PulsoError("The video encoder did not start") }
        writer.startSession(atSourceTime: .zero)
    }

    func add(_ image: () throws -> CIImage) async throws {
        while !input.isReadyForMoreMediaData {
            if writer.status == .failed { throw writer.error ?? PulsoError("Encoding failed") }
            try await Task.sleep(for: .milliseconds(2))
        }
        try autoreleasepool {
            var out: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &out)
            guard let out else { throw PulsoError("Out of memory while encoding") }
            ClipRenderer.context.render(try image(), to: out, bounds: CGRect(x: 0, y: 0, width: width, height: height), colorSpace: space)
            if !adaptor.append(out, withPresentationTime: CMTime(value: CMTimeValue(frames), timescale: CMTimeScale(fps))) { throw writer.error ?? PulsoError("Encoding failed") }
        }
        frames += 1
    }
    func cancel() { writer.cancelWriting() }
    func finish() async throws {
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? PulsoError("Encoding failed") }
    }
}
