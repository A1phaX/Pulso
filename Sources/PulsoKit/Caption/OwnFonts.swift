import CoreText
import Foundation

/// Fonts the person added to PULSO. They are copied into PULSO's own folder and work only inside PULSO.
public enum OwnFonts {
    static var folder: URL { Paths.home.appending(path: "fonts") }
    static func families(_ u: URL) -> [String] { ((CTFontManagerCreateFontDescriptorsFromURL(u as CFURL) as? [CTFontDescriptor]) ?? []).compactMap { CTFontDescriptorCopyAttribute($0, kCTFontFamilyNameAttribute) as? String }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }
    private static func files() -> [URL] { ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { ["ttf", "otf", "ttc", "otc"].contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent < $1.lastPathComponent } }
    /// Makes the saved fonts usable. Safe to call more than once.
    @discardableResult public static func load() -> [String] { files().flatMap { u in CTFontManagerRegisterFontsForURL(u as CFURL, .process, nil); return families(u) } }
    /// Returns the family names, so the first can be chosen straight away.
    public static func add(_ u: URL) throws -> [String] {
        let f = families(u); guard ["ttf", "otf", "ttc", "otc"].contains(u.pathExtension.lowercased()), !f.isEmpty else { throw PulsoError("\(u.lastPathComponent) is not a font PULSO can use. Choose a .ttf or .otf file.") }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let to = folder.appending(path: u.lastPathComponent)
        if !FileManager.default.fileExists(atPath: to.path) { try FileManager.default.copyItem(at: u, to: to) }
        CTFontManagerRegisterFontsForURL(to as CFURL, .process, nil); Fonts.forget(); return f
    }
}
