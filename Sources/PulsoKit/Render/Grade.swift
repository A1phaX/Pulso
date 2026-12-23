import CoreImage
import Foundation

/// A colour treatment. Everything at its default leaves the picture as it is.
public struct Grade: Codable, Hashable, Sendable {
    public var name = "Natural"
    public var brightness = 0.0, contrast = 1.0, saturation = 1.0
    /// -1 cool to 1 warm.
    public var warmth = 0.0
    /// 0 none to 1 strong.
    public var vignette = 0.0, grain = 0.0
    /// Raises the blacks, as on faded film.
    public var fade = 0.0
    public init(_ name: String = "Natural", brightness: Double = 0, contrast: Double = 1, saturation: Double = 1, warmth: Double = 0, vignette: Double = 0, grain: Double = 0, fade: Double = 0) {
        self.name = name; self.brightness = brightness; self.contrast = contrast; self.saturation = saturation; self.warmth = warmth; self.vignette = vignette; self.grain = grain; self.fade = fade
    }
    public static let natural = Grade()
    public static let presets: [Grade] = [
        natural,
        Grade("Warm", contrast: 1.04, saturation: 1.06, warmth: 0.45),
        Grade("Cool", contrast: 1.05, saturation: 0.95, warmth: -0.45),
        Grade("Dark", brightness: -0.09, contrast: 1.12, saturation: 0.82, warmth: -0.08, vignette: 0.7),
        Grade("Vibrant", brightness: 0.01, contrast: 1.12, saturation: 1.38),
        Grade("Muted", contrast: 0.92, saturation: 0.55, warmth: 0.05, fade: 0.06),
        Grade("Black and white", contrast: 1.15, saturation: 0, vignette: 0.25),
        Grade("Vintage", contrast: 0.94, saturation: 0.72, warmth: 0.5, vignette: 0.4, grain: 0.55, fade: 0.08),
    ]
    public static func preset(_ n: String) -> Grade? { presets.first { $0.name.caseInsensitiveCompare(n) == .orderedSame } }
    public var isNatural: Bool { var g = self; g.name = "Natural"; return g == .natural }

    /// The Dark look holds back on a video that is already dark, so faces do not sink into black. Colours a person set themselves stay as they are.
    public func eased(for light: Double?) -> Grade {
        guard let light, self == Grade.preset("Dark") else { return self }
        let k = min(1, max(0.15, (light - 45) / 55)); var g = self
        g.brightness *= k; g.contrast = 1 + (contrast - 1) * k; g.vignette *= max(0.4, k); return g
    }
    /// Average lightness of a stretch of video, 0 to 255.
    public static func light(_ u: URL, _ i: MediaInfo, start: Double, span: Double) throws -> Double? {
        let r = try FrameReader(u, start: start, duration: span, width: 160, height: max(2, i.height * 160 / max(1, i.width)), fps: min(2, 24 / max(1, span)))
        var sum = 0.0, n = 0.0; while let b = try r.next() { try Task.checkCancellation(); let g = lumaGrid(b); sum += g.reduce(0, +) / Double(g.count); n += 1 }
        return n > 0 ? sum / n : nil
    }
    func suited(_ j: RenderJob) -> Grade {
        guard self == Grade.preset("Dark") else { return self }
        do { let l = try Grade.light(j.source, j.info, start: j.start, span: j.span), g = eased(for: l); log("dark look: footage lightness \(l.map { Int($0) } ?? -1), brightness \(g.brightness), contrast \(g.contrast)"); return g }
        catch { log("dark look: lightness not measured, \(error)"); return self }
    }

    /// `frame` only moves the grain, so still shots do not have frozen specks.
    func apply(_ i: CIImage, in r: CGRect, frame: Int) -> CIImage {
        if isNatural { return i }
        var o = i
        if warmth != 0 { o = o.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 6500 - warmth * 1900, y: 0)]) }
        if brightness != 0 || contrast != 1 || saturation != 1 { o = o.applyingFilter("CIColorControls", parameters: ["inputBrightness": brightness, "inputContrast": contrast, "inputSaturation": saturation]) }
        if fade > 0 {
            let k = 1 - fade
            o = o.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: k, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: k, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: k, w: 0), "inputBiasVector": CIVector(x: fade, y: fade, z: fade, w: 0)])
        }
        if vignette > 0 {
            let far = hypot(r.width, r.height) / 2
            let edge = CIFilter(name: "CIRadialGradient", parameters: ["inputCenter": CIVector(x: r.midX, y: r.midY), "inputRadius0": far * 0.45, "inputRadius1": far * 1.08, "inputColor0": CIColor(red: 0, green: 0, blue: 0, alpha: 0), "inputColor1": CIColor(red: 0, green: 0, blue: 0, alpha: vignette * 0.85)])!.outputImage!.cropped(to: r)
            o = edge.composited(over: o)
        }
        if grain > 0 {
            let a = grain * 0.16, noise = CIFilter(name: "CIRandomGenerator")!.outputImage!.transformed(by: CGAffineTransform(translationX: CGFloat(frame * 97 % 401), y: CGFloat(frame * 53 % 397))).cropped(to: r)
                .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 1, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 1, y: 0, z: 0, w: 0), "inputBVector": CIVector(x: 1, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1)])
            // Lightens and darkens equally, so the picture keeps its brightness.
            o = noise.applyingFilter("CISoftLightBlendMode", parameters: ["inputBackgroundImage": o]).applyingFilter("CIDissolveTransition", parameters: ["inputTargetImage": o, "inputTime": 1 - min(1, a * 4)])
        }
        return o.cropped(to: r)
    }
}
