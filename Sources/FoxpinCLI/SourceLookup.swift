import Foundation
import FoxpinCore

/// Explicit, single-marker lookup only. The installed skill may be absent or
/// customized. Always run the bundled helper, never a program from the checkout.
enum SourceLookup {
    private struct Report: Decodable {
        struct Candidate: Decodable {
            let file: String
            let line: Int
            let column: Int
            let tag: String
            let via: [String]
            let `repeat`: Bool?
        }
        let number: Int
        let limited: Bool
        let tagCandidates: [Candidate]
    }

    static func run(_ marker: Marker, structured: Bool) throws -> String {
        let detail = Detail(marker, sections: [.components, .dom])
        guard detail.dom != nil else { throw ArchiveError.unavailable }
        let program = Resources.skill.deletingLastPathComponent().appendingPathComponent("sources.py")
        let task = Process()
        let input = Pipe()
        let output = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        task.arguments = ["-I", "-S", program.path]
        task.environment = ["PATH": "/usr/bin:/bin"]
        task.standardInput = input
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        let data = try Coding.encoder.encode(detail)
        guard data.count <= 131072 else { throw ArchiveError.unavailable }
        do {
            try task.run()
            try input.fileHandleForWriting.write(contentsOf: data)
            try input.fileHandleForWriting.close()
        } catch {
            try? input.fileHandleForWriting.close()
            throw ArchiveError.unavailable
        }
        let result = output.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0, let report = try? JSONDecoder().decode(Report.self, from: result),
            report.number == marker.number
        else { throw ArchiveError.unavailable }
        if structured { return String(decoding: result, as: UTF8.self) }
        var lines = ["[#\(marker.number)] · " + localizedText("Pistes locales à vérifier")]
        // Avoid burying an observed source or matched parent import under
        // unrelated controls with the same label. JSON keeps the full report.
        let strong = Set(["usage", "template", "targetAnnotation", "componentTag", "ownerImport"])
        let focused = report.tagCandidates.filter { !strong.isDisjoint(with: $0.via) }
        let candidates = focused.isEmpty ? report.tagCandidates : focused
        for item in candidates.prefix(6) {
            let hints = item.via + (item.repeat == true ? ["v-for"] : [])
            lines.append("\(item.file):\(item.line):\(item.column) · \(item.tag) · \(hints.joined(separator: ", "))")
        }
        if report.tagCandidates.isEmpty { lines.append("—") }
        if report.limited || candidates.count > 6 { lines.append("… · `--json`") }
        return lines.joined(separator: "\n") + "\n"
    }
}
