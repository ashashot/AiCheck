import Foundation

/// A program the user has installed for the terminal, such as `claude` or `codex`.
enum CommandLineTool {
    /// An app opened from Finder gets a bare PATH, so look where installers put the program,
    /// then ask the login shell.
    static func locate(_ name: String, alsoIn folders: [String] = []) async -> URL? {
        let known = ["\(URL.homeDirectory.path)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"] + folders
        if let path = known.map({ "\($0)/\(name)" }).first(where: FileManager.default.isExecutableFile) {
            return URL(filePath: path)
        }

        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let output = try? await runProcess(
            URL(filePath: shell), ["-lic", "command -v \(name)"], timeout: .seconds(10)
        )
        let path = output.map { String(decoding: $0.stdout, as: UTF8.self) }?
            .split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
        return path.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: path) ? URL(filePath: path) : nil
    }

    /// The program's own folder comes first: a script installed there finds its interpreter next to it.
    static func searchPath(for executable: URL) -> String {
        "\(executable.deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    }

    /// An empty folder to run in, so that the program finds no project there.
    static func workFolder(_ name: String) throws -> URL {
        let folder = URL.applicationSupportDirectory.appending(path: "AiCheck/\(name)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
