import CoreText
import Foundation

/// Each face is looked up once and then only resized. A lookup asks a macOS service and waits for its answer,
/// and eight at the same moment once left every worker waiting.
enum Fonts {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [String: CTFont] = [:]

    /// A font added later can take the place of one that stood in for it.
    static func forget() { lock.lock(); known = [:]; lock.unlock() }
    static func font(_ family: String, _ weight: Double, _ size: CGFloat) -> CTFont {
        lock.lock(); defer { lock.unlock() }
        let key = "\(family) \(weight)"
        let base = known[key] ?? CTFontCreateWithFontDescriptor(CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: family, kCTFontTraitsAttribute: [kCTFontWeightTrait: weight]] as CFDictionary), 100, nil)
        known[key] = base
        return CTFontCreateCopyWithAttributes(base, size, nil, nil)
    }
}
