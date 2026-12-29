import Foundation

/// Where things live. Two environment variables let a test run use a copy of the folder.
enum Config {
    static let env = ProcessInfo.processInfo.environment
    /// The folder of the /worklight skill on the Mac where this app began. Only an app that was set up before there was a first start for everybody uses it.
    private static let firstFolder = NSHomeDirectory() + "/Documents/morning-brief"
    /// The app makes the brief by itself, in its own folder, with its own rules and without Python. Everybody who starts new works like this.
    static var own: Bool { env["WORKLIGHT_OWN"] == "1" || UserDefaults.standard.bool(forKey: "ownBrief") || (env["WORKLIGHT_FOLDER"] == nil && UserDefaults.standard.string(forKey: "folder") == nil && !UserDefaults.standard.bool(forKey: "setupDone")) }
    static var defaultFolder: String { own ? support.appendingPathComponent("brief").path : firstFolder }
    /// Who the prompts talk about: the first name of the person.
    static var me: String { (Profile.current.name ?? NSFullUserName()).split(separator: " ").first.map(String.init) ?? "the user" }
    static var fullName: String { Profile.current.name ?? NSFullUserName() }
    static var about: String { let p = Profile.current; return own ? (p.role ?? .other).words + (p.company.map { " at \($0)" } ?? "") : "a product designer" }
    static var team: String { own ? "the team" : "the team" }
    static var companyName: String { own ? Profile.current.company ?? "the company" : "the company" }
    static let prototypeFolder = NSHomeDirectory() + "/Documents/prototype"
    /// Where the work on a task may change files.
    static var workFolders: [String] { own ? (Profile.current.folders ?? []).map(\.path) : [prototypeFolder] }
    /// Who this version of Worklight is for. It stands beside the logo.
    static let edition = (en: "Product design", sr: "Product dizajn")
    static var site: String { own ? Profile.current.site ?? "https://your-company.atlassian.net" : "https://your-company.atlassian.net" }
    static var jira: String { site + "/browse/" }
    /// The staging of the first team. The company is the test company that the catalog there works with.
    static let staging = "https://staging.example.com", stagingAdmin = "https://admin.staging.example.com", stagingCompany = "demo"

    static var folder: URL {
        URL(fileURLWithPath: env["WORKLIGHT_FOLDER"] ?? (own ? nil : UserDefaults.standard.string(forKey: "folder")) ?? defaultFolder)
    }

    /// Off unless the person turns it on in the settings: then Claude asks before it sends or changes something.
    static var asksFirst: Bool { UserDefaults.standard.bool(forKey: "askFirst") }

    static var support: URL {
        let base = env["WORKLIGHT_SUPPORT"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Worklight")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    static var claude: String? {
        [NSHomeDirectory() + "/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static var resources: URL {
        // In the finished app the files sit in Contents/Resources. In a test run they sit in the package bundle.
        if let r = Bundle.main.resourceURL, FileManager.default.fileExists(atPath: r.appendingPathComponent("Resources/logo.svg").path) {
            return r.appendingPathComponent("Resources")
        }
        return Bundle.module.resourceURL!.appendingPathComponent("Resources")
    }

    /// The environment for Claude Code: the person's own login, never an API key, and a PATH that finds node and python.
    static var childEnvironment: [String: String] {
        var e = env.filter { $0.key != "ANTHROPIC_API_KEY" && $0.key != "ANTHROPIC_AUTH_TOKEN" && !$0.key.hasPrefix("CLAUDE") && !$0.key.hasPrefix("WORKLIGHT") }
        let first = [NSHomeDirectory() + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
        #if DEBUG
        if let c = env["WORKLIGHT_CLAUDE_HOME"] { e["CLAUDE_CONFIG_DIR"] = c } // a test with its own, empty Claude Code
        #endif
        e["PATH"] = (first + (e["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin").split(separator: ":").map(String.init).filter { !first.contains($0) }).joined(separator: ":")
        return e
    }
}

enum Shell {
    /// Runs a short command and gives back its output. Not for Claude: that is ClaudeRun.
    static func run(_ tool: String, _ args: [String], in dir: URL? = nil) async -> (code: Int32, out: String) {
        await withCheckedContinuation { done in
            DispatchQueue.global().async {
                let p = Process(), pipe = Pipe()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
                p.arguments = [tool] + args
                p.environment = Config.childEnvironment
                if let dir { p.currentDirectoryURL = dir }
                p.standardOutput = pipe; p.standardError = pipe; p.standardInput = FileHandle.nullDevice
                do { try p.run() } catch { done.resume(returning: (-1, error.localizedDescription)); return }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                done.resume(returning: (p.terminationStatus, String(decoding: data, as: UTF8.self)))
            }
        }
    }
}
