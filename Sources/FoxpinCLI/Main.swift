import Darwin
import Foundation
import FoxpinCore

@main
struct FoxpinCommand {
    static func main() async {
        AppLanguage.configure((try? Preferences.load(root: Product.home))?.interfaceLanguage)
        do {
            let output = try await Command.run(Array(CommandLine.arguments.dropFirst()))
            FileHandle.standardOutput.write(Data(output.utf8))
        } catch {
            let selection = error as? MarkerSelectionError
            let issue = selection?.issue ?? (error as? ArchiveError) ?? (error is Reason ? .unavailable : .invalid)
            let message = selection?.message ?? (error as? Reason)?.message ?? issue.localizedDescription
            FileHandle.standardError.write(Data(("foxpin · \(message)\n").utf8))
            exit(issue.rawValue)
        }
    }
}
