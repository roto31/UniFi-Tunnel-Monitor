import Foundation
import AppKit

enum Actions {
    static let tunnelCheckBin = "/usr/local/bin/tunnel-check"

    /// Run a shell command, capture stdout+stderr, return (exitCode, output).
    @discardableResult
    static func run(_ launchPath: String, args: [String]) -> (Int32, String) {
        let p = Process()
        p.launchPath = launchPath
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do {
            try p.run()
        } catch {
            return (-1, "failed to launch: \(error.localizedDescription)")
        }
        p.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let out = String(data: data, encoding: .utf8) ?? ""
        return (p.terminationStatus, out)
    }

    /// Run a command with osascript admin-prompt (asks user for password via macOS).
    @discardableResult
    static func runAsRoot(_ command: String) -> (Int32, String) {
        // Escape double quotes for the AppleScript string literal.
        let escaped = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(escaped)\" with administrator privileges"
        return run("/usr/bin/osascript", args: ["-e", script])
    }

    static func checkNow() -> String {
        let label = AppBranding.launchDaemonLabel
        let (code, out) = runAsRoot("/bin/launchctl kickstart -k system/\(label)")
        return code == 0 ? "Kicked daemon." : "Failed (\(code)): \(out)"
    }

    static func testEmail() -> String {
        let (code, out) = run(tunnelCheckBin, args: ["--test-email"])
        return code == 0 ? "Email sent.\n\(out)" : "Email failed (\(code)).\n\(out)"
    }

    static func testNotify() -> String {
        let (code, out) = run(tunnelCheckBin, args: ["--test-notify"])
        return code == 0 ? "Notification fired.\n\(out)" : "Notify failed (\(code)).\n\(out)"
    }

    static func resetState() -> String {
        let (code, out) = runAsRoot("\(tunnelCheckBin) --reset")
        return code == 0 ? "State reset to UP/0." : "Reset failed (\(code)): \(out)"
    }

    static func sshTest() -> String {
        let (code, out) = runAsRoot("\(tunnelCheckBin) --ssh-test")
        return code == 0 ? "OK\n\(out)" : "SSH test failed (\(code)):\n\(out)"
    }

    static func spokeSshTest() -> String {
        let (code, out) = runAsRoot("\(tunnelCheckBin) --spoke-test")
        return code == 0 ? "OK\n\(out)" : "Spoke SSH test failed (\(code)):\n\(out)"
    }

    static func installSpokeChecker() -> String {
        let label = AppBranding.launchDaemonLabel
        let (code, out) = runAsRoot("\(tunnelCheckBin) --spoke-install-checker && /bin/launchctl kickstart -k system/\(label)")
        return code == 0 ? "Spoke checker installed.\n\(out)" : "Install failed (\(code)):\n\(out)"
    }

    /// Preferred path after pkg install; falls back to the repo-relative copy for developers.
    static var noipScriptPath: String {
        let packaged = "/opt/tunnel-monitor/noip-updater/noip-mac.zsh"
        if FileManager.default.isExecutableFile(atPath: packaged) {
            return packaged
        }
        return packaged
    }

    /// Run No-IP install with secrets on stdin only (never argv). User context, not root.
    static func runNoIPInstall(stdin: String) async -> (Int32, String) {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let script = noipScriptPath
                guard FileManager.default.fileExists(atPath: script) else {
                    cont.resume(returning: (2, "ERROR: No-IP script not found at \(script). Install Tunnel Monitor.pkg 1.8.0+ first.\n"))
                    return
                }
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/bin/zsh")
                p.arguments = [script, "install", "--non-interactive"]
                let inPipe = Pipe()
                let outPipe = Pipe()
                p.standardInput = inPipe
                p.standardOutput = outPipe
                p.standardError = outPipe
                do {
                    try p.run()
                } catch {
                    cont.resume(returning: (-1, "failed to launch: \(error.localizedDescription)"))
                    return
                }
                if let data = stdin.data(using: .utf8) {
                    inPipe.fileHandleForWriting.write(data)
                }
                try? inPipe.fileHandleForWriting.close()
                p.waitUntilExit()
                let data = outPipe.fileHandleForReading.readDataToEndOfFile()
                let out = String(data: data, encoding: .utf8) ?? ""
                cont.resume(returning: (p.terminationStatus, out))
            }
        }
    }

    /// Opens Terminal without blocking the main thread (required for MenuBarExtra actions).
    static func openInTerminal(_ command: String) {
        Task { @MainActor in
            activateForUserAction()
        }
        Task.detached(priority: .userInitiated) {
            let escaped = escapeForAppleScript(command)
            let script = """
            tell application "Terminal"
                activate
                do script "\(escaped)"
            end tell
            """
            launchDetached(launchPath: "/usr/bin/osascript", args: ["-e", script])
        }
    }

    @MainActor
    private static func activateForUserAction() {
        let shell = TunnelMonitorAppDelegate.sharedShell
        let restoreAccessory = shell?.showDockIcon == false
        if restoreAccessory {
            NSApp.setActivationPolicy(.regular)
        }
        NSApp.activate(ignoringOtherApps: true)
        if restoreAccessory {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                shell?.applyActivationPolicy()
            }
        }
    }

    private static func escapeForAppleScript(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func launchDetached(launchPath: String, args: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = args
        try? process.run()
    }

    @MainActor
    static func revealLog() {
        NSWorkspace.shared.selectFile(MonitorPaths.logFile, inFileViewerRootedAtPath: MonitorPaths.installDir)
    }

    @MainActor
    static func openStateInFinder() {
        NSWorkspace.shared.selectFile(MonitorPaths.stateFile, inFileViewerRootedAtPath: MonitorPaths.installDir)
    }

    static func editConfig() -> String {
        openInTerminal("sudo -e \(MonitorPaths.config)")
        return "Opening Terminal to edit config.env (admin password required)."
    }

    static func tailLog() -> String {
        openInTerminal("tail -f \(MonitorPaths.logFile)")
        return "Opening log tail in Terminal."
    }

    @MainActor
    static func copySSHPubkeyCommand() -> String {
        // bash -lc uses double quotes so ${...} expands after sourcing config.env.
        let cmd = #"""
        /bin/bash -lc "set -a; . /opt/tunnel-monitor/config.env 2>/dev/null; echo \"${UDR7_USER:-${ROUTER_USER:-root}}@${UDR7_HOST:-${ROUTER_HOST}}\""
        """#
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: " ")

        let (code, out) = runAsRoot(cmd)
        let target = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if code != 0 || target.isEmpty || target == "@" {
            return "Could not read SSH user@host from config (set UDR7_* or ROUTER_*). Exit \(code): \(out)"
        }
        let clip = "sudo cat /opt/tunnel-monitor/.ssh/id_ed25519.pub | ssh \(target) 'mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 700 ~/.ssh && chmod 600 ~/.ssh/authorized_keys'"
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(clip, forType: .string)
        return "Copied to clipboard:\n\(clip)"
    }
}
