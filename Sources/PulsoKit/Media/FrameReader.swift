import CoreVideo
import Foundation

/// Streams decoded frames from ffmpeg as NV12 pixel buffers at a constant rate.
/// Decoding runs on the CPU: copying hardware-decoded frames back out was six times slower on an M2.
/// FFmpeg handles every container, variable frame rates and rotation in one place.
public final class FrameReader {
    private let p = Process(), pipe = Pipe(), err = Pipe()
    private let fh: UnsafeMutablePointer<FILE>
    public let width: Int, height: Int
    private var pool: CVPixelBufferPool?

    public init(_ url: URL, start: Double, duration: Double, width: Int, height: Int, fps: Double, keyframesOnly: Bool = false) throws {
        let w = width & ~1, h = height & ~1
        self.width = w; self.height = h
        p.executableURL = URL(fileURLWithPath: try Tool.ffmpeg.require())
        p.arguments = ["-hide_banner", "-nostdin", "-loglevel", keyframesOnly ? "fatal" : "error"] + (keyframesOnly ? ["-skip_frame", "nokey"] : []) + [
                       "-ss", String(format: "%.4f", start), "-i", url.path, "-t", String(format: "%.4f", duration), "-map", "0:V:0", "-an", "-sn",
                       "-vf", "fps=\(fps):start_time=0,scale=\(w):\(h):out_color_matrix=bt709:out_range=tv,setsar=1,format=nv12", "-f", "rawvideo", "pipe:1"]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = pipe; p.standardError = err
        CVPixelBufferPoolCreate(nil, nil, [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferWidthKey: w, kCVPixelBufferHeightKey: h,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferMetalCompatibilityKey: true,
        ] as CFDictionary, &pool)
        try p.run()
        guard let f = fdopen(dup(pipe.fileHandleForReading.fileDescriptor), "rb") else { throw PulsoError("Could not read video frames") }
        setvbuf(f, nil, _IOFBF, 1 << 20)
        fh = f
    }

    public func next() throws -> CVPixelBuffer? {
        var out: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool!, &out)
        guard let b = out else { throw PulsoError("Out of memory while decoding video") }
        CVPixelBufferLockBaseAddress(b, [])
        defer { CVPixelBufferUnlockBaseAddress(b, []) }
        for plane in 0..<2 {
            let base = CVPixelBufferGetBaseAddressOfPlane(b, plane)!, stride = CVPixelBufferGetBytesPerRowOfPlane(b, plane)
            for y in 0..<(plane == 0 ? height : height / 2) where fread(base + y * stride, 1, width, fh) != width {
                return nil
            }
        }
        for (k, v) in [(kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2), (kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2), (kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2)] {
            CVBufferSetAttachment(b, k, v, .shouldPropagate)
        }
        return b
    }

    /// Close our ends first: ffmpeg may be blocked writing a frame nobody will read, and only a closed pipe wakes it.
    deinit {
        fclose(fh); try? pipe.fileHandleForReading.close(); try? err.fileHandleForReading.close()
        if p.isRunning { p.terminate() }
    }
    var processID: Int32 { p.processIdentifier }
}
