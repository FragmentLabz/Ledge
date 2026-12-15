import Foundation
import Observation

/// What Claude Code is up to.
enum ClaudeState: Equatable {
    case idle
    case working(project: String, tool: String?, since: Date)
    case needsYou(project: String)
}

/// Shows Claude Code's progress in the notch.
///
/// How it works: Claude Code can run a small script at moments like "you sent a
/// prompt", "about to use a tool" and "finished" (it calls these *hooks*). Our script
/// (installed by `ClaudeCodeSetup`) turns each moment into a link like
///
///     ledge://claude?event=tool&tool=Bash&project=Ledge
///
/// and macOS hands that link to Ledge, because Ledge registered the `ledge://`
/// scheme in its Info.plist. No server, no polling: Ledge only hears about it when
/// something happens.
@Observable
final class ClaudeCodeMonitor {
    var state: ClaudeState = .idle

    /// Called when Claude finishes: project name and how long it took.
    @ObservationIgnored var onDone: ((String, TimeInterval) -> Void)?
    @ObservationIgnored private var startedAt: Date?
    @ObservationIgnored private var lastEvent = Date()
    @ObservationIgnored private var staleTimer: Timer?

    var isActive: Bool { state != .idle }

    func handle(_ url: URL) {
        guard url.scheme == "ledge", url.host == "claude" else { return }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? {
            guard let raw = items.first(where: { $0.name == name })?.value, !raw.isEmpty else { return nil }
            return raw
        }

        let project = value("project") ?? "Claude Code"
        lastEvent = Date()

        switch value("event") ?? "" {
        case "prompt":
            startedAt = Date()
            state = .working(project: project, tool: nil, since: startedAt ?? Date())
        case "tool":
            let since = startedAt ?? Date()
            startedAt = since
            state = .working(project: project, tool: value("tool"), since: since)
        case "notify":
            state = .needsYou(project: project)
        case "stop":
            let took = startedAt.map { Date().timeIntervalSince($0) } ?? 0
            startedAt = nil
            state = .idle
            onDone?(project, took)
        case "end":
            startedAt = nil
            state = .idle
        default:
            break
        }
        watchForStale()
    }

    /// If Claude Code is closed mid-task we never hear "stop", so give up after 15 quiet minutes.
    private func watchForStale() {
        staleTimer?.invalidate()
        guard isActive else { return }
        staleTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            guard let self else { return }
            if Date().timeIntervalSince(self.lastEvent) > 15 * 60 {
                self.state = .idle
                self.startedAt = nil
                self.staleTimer?.invalidate()
            }
        }
        staleTimer?.tolerance = 10
    }

    /// "Bash" -> "Running a command", etc.
    static func describe(tool: String?) -> String {
        guard let tool else { return "Thinking" }
        switch tool {
        case "Bash": return "Running a command"
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return "Editing files"
        case "Read": return "Reading files"
        case "Grep", "Glob", "LS": return "Searching"
        case "WebFetch", "WebSearch": return "Browsing the web"
        case "Task", "Agent": return "Running a sub-agent"
        case "TodoWrite": return "Planning"
        default: return tool
        }
    }
}

/// One-click setup: installs the hook script and adds it to Claude Code's settings.
enum ClaudeCodeSetup {
    static let folder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".ledge")
    static let script = folder.appendingPathComponent("claude-hook.sh")
    static let settingsFile = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent(".claude")
        .appendingPathComponent("settings.json")

    /// Claude Code event name -> the word our script passes on (and a tool matcher if needed).
    private static let events: [(name: String, word: String, matcher: String?)] = [
        ("UserPromptSubmit", "prompt", nil),
        ("PreToolUse", "tool", "*"),
        ("Notification", "notify", nil),
        ("Stop", "stop", nil),
        ("SessionEnd", "end", nil),
    ]

    private static let scriptBody = """
    #!/bin/sh
    # Installed by Ledge. Claude Code runs this at key moments (see ~/.claude/settings.json)
    # and it tells Ledge what's happening via a ledge:// link. It exits straight away.
    event="$1"
    input="$(cat | tr -d '\\n')"
    tool=$(printf '%s' "$input" | sed -nE 's/.*"tool_name" *: *"([^"]*)".*/\\1/p')
    cwd=$(printf '%s' "$input" | sed -nE 's/.*"cwd" *: *"([^"]*)".*/\\1/p')
    project=$(basename "$cwd" 2>/dev/null | sed 's/ /%20/g')
    open -g "ledge://claude?event=$event&tool=$tool&project=$project" >/dev/null 2>&1 &
    exit 0

    """

    static var isInstalled: Bool {
        guard FileManager.default.fileExists(atPath: script.path),
              let text = try? String(contentsOf: settingsFile, encoding: .utf8) else { return false }
        return text.contains(".ledge/claude-hook.sh")
    }

    enum SetupError: LocalizedError {
        case unreadableSettings
        var errorDescription: String? {
            "Claude Code's settings file isn't valid JSON, so Ledge left it alone. Fix ~/.claude/settings.json and try again."
        }
    }

    /// Install (or re-install) the hooks. Safe to run more than once.
    static func install() throws {
        let fm = FileManager.default

        // 1. The script.
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try scriptBody.write(to: script, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        // 2. Claude Code's settings: read what's there, keep all of it, add our hooks.
        try fm.createDirectory(at: settingsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        var json: [String: Any] = [:]
        if fm.fileExists(atPath: settingsFile.path) {
            let data = try Data(contentsOf: settingsFile)
            if !data.isEmpty {
                guard let existing = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    throw SetupError.unreadableSettings
                }
                json = existing
                // Keep a copy of the original, just in case.
                try data.write(to: settingsFile.appendingPathExtension("ledge-backup"))
            }
        }

        var hooks = json["hooks"] as? [String: Any] ?? [:]
        for event in events {
            var entries = hooks[event.name] as? [[String: Any]] ?? []
            let alreadyThere = entries.contains { entry in
                let commands = (entry["hooks"] as? [[String: Any]]) ?? []
                return commands.contains { ($0["command"] as? String)?.contains(".ledge/claude-hook.sh") == true }
            }
            if !alreadyThere {
                var entry: [String: Any] = [
                    "hooks": [["type": "command", "command": "\"\(script.path)\" \(event.word)"]],
                ]
                if let matcher = event.matcher { entry["matcher"] = matcher }
                entries.append(entry)
            }
            hooks[event.name] = entries
        }
        json["hooks"] = hooks

        let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .withoutEscapingSlashes])
        try data.write(to: settingsFile, options: .atomic)
    }
}
