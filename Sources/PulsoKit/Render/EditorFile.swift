import Foundation

/// The cuts as a timeline for another editor. The recording itself is not copied, the file only points to it.
public enum EditorFile {
    public enum Kind: String, CaseIterable, Sendable { case finalCut = "Final Cut Pro", premiere = "Premiere Pro or DaVinci Resolve"; public var ending: String { self == .finalCut ? "fcpxml" : "xml" } }
    /// Frame rates as editors count them: 59.94 is 60000 over 1001.
    static func rate(_ fps: Double) -> (top: Int, bottom: Int) {
        let near = max(1, Int(fps.rounded())); return abs(fps - Double(near) * 1000 / 1001) < 0.006 * Double(near) / 24 && abs(fps - Double(near)) > 0.002 ? (near * 1000, 1001) : (near, 1)
    }
    static func esc(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;").filter { $0.unicodeScalars.allSatisfy { $0.value >= 32 } } }
    /// What stays of a clip, in whole frames of the recording.
    static func kept(_ j: RenderJob, _ fps: Double) -> [Range<Int>] {
        func f(_ t: Double) -> Int { Int((t * fps).rounded()) }
        var out: [Range<Int>] = [], a = j.start
        for s in j.skips.sorted(by: { $0.lowerBound < $1.lowerBound }) { let x = max(a, s.lowerBound), y = min(j.end, s.upperBound); guard y > x else { continue }; if f(x) > f(a) { out.append(f(a)..<f(x)) }; a = y }
        if f(j.end) > f(a) { out.append(f(a)..<f(j.end)) }; return out
    }
    public static func make(_ jobs: [(RenderJob, Candidate)], project: String, _ kind: Kind) -> String { kind == .finalCut ? finalCut(jobs, project) : premiere(jobs, project) }

    static func finalCut(_ jobs: [(RenderJob, Candidate)], _ project: String) -> String {
        guard let j0 = jobs.first?.0 else { return "" }
        let i = j0.info, r = rate(i.fps), fps = Double(r.top) / Double(r.bottom), size = j0.settings.size, total = Int(i.duration * fps)
        func t(_ frames: Int) -> String { frames == 0 ? "0s" : "\(frames * r.bottom)/\(r.top)s" }
        var x = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE fcpxml>
        <fcpxml version="1.10">
          <resources>
            <format id="r1" frameDuration="\(r.bottom)/\(r.top)s" width="\(i.width)" height="\(i.height)" colorSpace="1-1-1 (Rec. 709)"/>
            <format id="r2" frameDuration="\(r.bottom)/\(r.top)s" width="\(size.width)" height="\(size.height)" colorSpace="1-1-1 (Rec. 709)"/>
            <asset id="r3" name="\(esc(j0.source.deletingPathExtension().lastPathComponent))" start="0s" duration="\(t(total))" hasVideo="1" format="r1"\(i.hasAudio ? " hasAudio=\"1\" audioSources=\"1\" audioChannels=\"2\" audioRate=\"48000\"" : "")>
              <media-rep kind="original-media" src="\(esc(j0.source.absoluteString))"/>
            </asset>
          </resources>
          <library>
            <event name="\(esc(project))">

        """
        for (j, c) in jobs {
            let parts = kept(j, fps); var at = 0
            x += "      <project name=\"\(esc(c.title))\">\n        <sequence format=\"r2\" duration=\"\(t(parts.reduce(0) { $0 + $1.count }))\" tcStart=\"0s\" tcFormat=\"NDF\">\n          <spine>\n"
            for (k, p) in parts.enumerated() {
                x += "            <asset-clip ref=\"r3\" offset=\"\(t(at))\" name=\"\(esc(c.title))\" start=\"\(t(p.lowerBound))\" duration=\"\(t(p.count))\">\n              <adjust-conform type=\"fill\"/>\n"
                if k == 0 { x += "              <marker start=\"\(t(p.lowerBound))\" duration=\"\(t(1))\" value=\"\(esc(c.title))\"/>\n" }
                x += "            </asset-clip>\n"; at += p.count
            }
            x += "          </spine>\n        </sequence>\n      </project>\n"
        }
        return x + "    </event>\n  </library>\n</fcpxml>\n"
    }

    /// The older XML that Premiere Pro and DaVinci Resolve both open.
    static func premiere(_ jobs: [(RenderJob, Candidate)], _ project: String) -> String {
        guard let j0 = jobs.first?.0 else { return "" }
        let i = j0.info, r = rate(i.fps), fps = Double(r.top) / Double(r.bottom), size = j0.settings.size, base = Int((Double(r.top) / Double(r.bottom)).rounded()), total = Int(i.duration * fps)
        let speed = "<rate><timebase>\(base)</timebase><ntsc>\(r.bottom == 1001 ? "TRUE" : "FALSE")</ntsc></rate>", scale = max(Double(size.width) / Double(max(1, i.width)), Double(size.height) / Double(max(1, i.height))) * 100
        let whole = "<file id=\"file-1\"><name>\(esc(j0.source.lastPathComponent))</name><pathurl>\(esc(j0.source.absoluteString.replacingOccurrences(of: "file:///", with: "file://localhost/")))</pathurl>\(speed)<duration>\(total)</duration><media><video><samplecharacteristics><width>\(i.width)</width><height>\(i.height)</height></samplecharacteristics></video>\(i.hasAudio ? "<audio><samplecharacteristics><depth>16</depth><samplerate>48000</samplerate></samplecharacteristics><channelcount>2</channelcount></audio>" : "")</media></file>"
        var first = true, x = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE xmeml>\n<xmeml version=\"5\">\n<project>\n<name>\(esc(project))</name>\n<children>\n"
        for (n, (j, c)) in jobs.enumerated() {
            let parts = kept(j, fps), long = parts.reduce(0) { $0 + $1.count }
            func track(_ kind: String) -> String {
                var at = 0, s = "<track>\n"
                for (k, p) in parts.enumerated() {
                    let file = first ? whole : "<file id=\"file-1\"/>"; first = false
                    let link = i.hasAudio ? ["video", "audio"].map { "<link><linkclipref>c\(n)-\(k)-\($0)</linkclipref><mediatype>\($0)</mediatype><trackindex>1</trackindex><clipindex>\(k + 1)</clipindex></link>" }.joined() : ""
                    let motion = kind == "video" ? "<filter><effect><name>Basic Motion</name><effectid>basic</effectid><effectcategory>motion</effectcategory><effecttype>motion</effecttype><mediatype>video</mediatype><parameter><parameterid>scale</parameterid><name>Scale</name><valuemin>0</valuemin><valuemax>1000</valuemax><value>\(String(format: "%.2f", scale))</value></parameter></effect></filter>" : "<sourcetrack><mediatype>audio</mediatype><trackindex>1</trackindex></sourcetrack>"
                    s += "<clipitem id=\"c\(n)-\(k)-\(kind)\"><name>\(esc(c.title))</name><duration>\(total)</duration>\(speed)<start>\(at)</start><end>\(at + p.count)</end><in>\(p.lowerBound)</in><out>\(p.upperBound)</out>\(file)\(motion)\(link)</clipitem>\n"; at += p.count
                }
                return s + "</track>\n"
            }
            x += "<sequence id=\"s\(n)\">\n<name>\(esc(c.title))</name>\n<duration>\(long)</duration>\n\(speed)\n<media>\n<video>\n<format><samplecharacteristics>\(speed)<width>\(size.width)</width><height>\(size.height)</height><pixelaspectratio>square</pixelaspectratio></samplecharacteristics></format>\n\(track("video"))</video>\n\(i.hasAudio ? "<audio>\n\(track("audio"))</audio>\n" : "")</media>\n</sequence>\n"
        }
        return x + "</children>\n</project>\n</xmeml>\n"
    }
}
