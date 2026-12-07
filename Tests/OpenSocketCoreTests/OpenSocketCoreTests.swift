import XCTest
@testable import OpenSocketCore

private struct MockCommandRunner: CommandRunner {
    let responses: [String: CommandResult]

    func run(executable: String, arguments: [String]) throws -> CommandResult {
        let key = ([executable] + arguments).joined(separator: " ")
        if let exact = responses[key] {
            return exact
        }
        if let prefixMatch = responses.first(where: { key.hasPrefix($0.key) }) {
            return prefixMatch.value
        }
        return CommandResult(exitCode: 0, stdout: "", stderr: "")
    }
}

final class OpenSocketCoreTests: XCTestCase {
    func testLsofParserHandlesIPv4IPv6WildcardAndDualStackDedup() {
        let sample = """
        p1234
        cnode
        u501
        Lalice
        n127.0.0.1:3000
        n[::1]:3000
        p5678
        cPython
        u501
        Lalice
        n*:8080
        p9999
        cOpen Socket
        u0
        Lroot
        n[::]:5000
        """

        let entries = LsofParser.parse(sample)
        XCTAssertEqual(entries.count, 3)

        XCTAssertEqual(entries[0].pid, 1234)
        XCTAssertEqual(entries[0].port, 3000)
        XCTAssertEqual(entries[0].command, "node")
        XCTAssertEqual(entries[0].addresses, ["127.0.0.1", "::1"])

        XCTAssertEqual(entries[1].pid, 9999)
        XCTAssertEqual(entries[1].port, 5000)
        XCTAssertEqual(entries[1].command, "Open Socket")
        XCTAssertEqual(entries[1].addresses, ["::"])
        XCTAssertEqual(entries[1].uid, 0)

        XCTAssertEqual(entries[2].pid, 5678)
        XCTAssertEqual(entries[2].port, 8080)
        XCTAssertEqual(entries[2].addresses, ["*"])
    }

    func testLsofParserHandlesEmptyOutput() {
        XCTAssertTrue(LsofParser.parse("").isEmpty)
        XCTAssertTrue(LsofParser.parse("\n\n").isEmpty)
    }

    func testParsePsOutputPreservesArgumentsWithSpaces() {
        let sample = """
         1234  1000  1234   501 alice  /Users/alice/.nvm/node /Users/alice/Developer/my app/node_modules/.bin/next dev -p 3000
         9001     1  9001     0 root     /System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter
        """

        let details = ProcessEnricher.parsePsOutput(sample)
        XCTAssertEqual(details.count, 2)
        XCTAssertEqual(details[1234]?.ppid, 1000)
        XCTAssertEqual(details[1234]?.pgid, 1234)
        XCTAssertEqual(details[1234]?.uid, 501)
        XCTAssertEqual(details[1234]?.user, "alice")
        XCTAssertTrue(details[1234]?.commandLine.contains("next dev -p 3000") == true)
        XCTAssertEqual(details[9001]?.uid, 0)
    }

    func testExtractAppBundleHandlesSpacesAndNestedHelpers() {
        let googleDrive = ProcessEnricher.extractAppBundle(
            from: "/Applications/Google Drive.app/Contents/MacOS/Google Drive --single_process"
        )
        XCTAssertEqual(googleDrive?.name, "Google Drive")
        XCTAssertEqual(googleDrive?.bundlePath, "/Applications/Google Drive.app")

        let nestedHelper = ProcessEnricher.extractAppBundle(
            from: "/Applications/CodeEditor.app/Contents/Frameworks/CodeEditor Helper.app/Contents/MacOS/CodeEditor Helper --type=renderer"
        )
        XCTAssertEqual(nestedHelper?.name, "CodeEditor")
        XCTAssertEqual(nestedHelper?.bundlePath, "/Applications/CodeEditor.app")

        XCTAssertNil(ProcessEnricher.extractAppBundle(from: "/opt/homebrew/bin/node server.js"))
    }

    func testAppMainExecutableNameOnlyMatchesTheAppItself() {
        XCTAssertEqual(
            ProcessEnricher.appMainExecutableName(from: "/Applications/Google Drive.app/Contents/MacOS/Google Drive --single_process"),
            "Google Drive"
        )
        XCTAssertNil(ProcessEnricher.appMainExecutableName(
            from: "/Applications/Xcode.app/Contents/Developer/Library/Frameworks/Python3.framework/Versions/3.9/Resources/Python.app/Contents/MacOS/Python -m http.server"
        ))
        XCTAssertNil(ProcessEnricher.appMainExecutableName(
            from: "/Applications/Editor.app/Contents/Frameworks/Editor Helper.app/Contents/MacOS/Editor Helper --type=renderer"
        ))
        XCTAssertNil(ProcessEnricher.appMainExecutableName(from: "/Applications/Editor.app/Contents/Helpers/launcher --pgroup"))
        XCTAssertNil(ProcessEnricher.appMainExecutableName(from: "/opt/homebrew/bin/node server.js"))
    }

    func testExtractScriptNameForPythonAndNode() {
        XCTAssertEqual(
            ProcessEnricher.extractScriptName(
                processName: "python3.15",
                commandLine: "/Users/alice/.cache/uv/bin/python -u /Users/alice/.cache/uv/bin/example-mcp"
            ),
            "example-mcp"
        )
        XCTAssertEqual(
            ProcessEnricher.extractScriptName(
                processName: "python3",
                commandLine: "/usr/bin/python3 -m http.server 8000"
            ),
            "http.server"
        )
        XCTAssertEqual(
            ProcessEnricher.extractScriptName(
                processName: "node",
                commandLine: "/opt/homebrew/bin/node /tmp/app/node_modules/.bin/vite --port 5173"
            ),
            "vite"
        )
        XCTAssertNil(
            ProcessEnricher.extractScriptName(
                processName: "python3",
                commandLine: "/usr/bin/python3 -c import socket"
            )
        )
    }

    func testIgnoredWorkingDirectories() {
        XCTAssertTrue(ProcessEnricher.isIgnoredWorkingDirectory("/"))
        XCTAssertTrue(ProcessEnricher.isIgnoredWorkingDirectory("/Users/alice/Library/Containers/com.example.Journal/Data"))
        XCTAssertTrue(ProcessEnricher.isIgnoredWorkingDirectory("/Users/alice/Developer"))
        XCTAssertTrue(ProcessEnricher.isIgnoredWorkingDirectory("/Users/alice"))
        XCTAssertFalse(ProcessEnricher.isIgnoredWorkingDirectory("/Users/alice/Developer/open-socket"))
    }

    func testDetectGitRepoAndWorktree() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("pm-git-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let repoDir = tempRoot.appendingPathComponent("my-repo")
        let subDir = repoDir.appendingPathComponent("apps/web")
        let gitDir = repoDir.appendingPathComponent(".git")
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: gitDir, withIntermediateDirectories: true)
        try "ref: refs/heads/feat/port-ui\n".write(
            to: gitDir.appendingPathComponent("HEAD"),
            atomically: true,
            encoding: .utf8
        )

        let detected = ProcessEnricher.detectGitRepo(startingAt: subDir.path)
        XCTAssertEqual(detected?.projectName, "my-repo")
        XCTAssertEqual(detected?.branch, "feat/port-ui")

        let worktreeDir = tempRoot.appendingPathComponent("my-repo-wt")
        let externalGitDir = tempRoot.appendingPathComponent("external-gitdir")
        try FileManager.default.createDirectory(at: worktreeDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: externalGitDir, withIntermediateDirectories: true)
        try "ref: refs/heads/fix/worktree\n".write(
            to: externalGitDir.appendingPathComponent("HEAD"),
            atomically: true,
            encoding: .utf8
        )
        try "gitdir: \(externalGitDir.path)\n".write(
            to: worktreeDir.appendingPathComponent(".git"),
            atomically: true,
            encoding: .utf8
        )

        let detectedWT = ProcessEnricher.detectGitRepo(startingAt: worktreeDir.path)
        XCTAssertEqual(detectedWT?.projectName, "my-repo-wt")
        XCTAssertEqual(detectedWT?.branch, "fix/worktree")
    }

    func testPortScannerResolvesParentAppAndCategories() throws {
        let lsofOutput = """
        p101
        cnode
        u501
        Lalice
        n127.0.0.1:3000
        p202
        cControlCenter
        u501
        Lalice
        n*:7000
        p303
        cpython3.15
        u501
        Lalice
        n127.0.0.1:53596
        p404
        cJournal
        u501
        Lalice
        n127.0.0.1:46530
        """
        let psOutput = """
          100     1   100   501 alice  /Applications/Ghostty.app/Contents/MacOS/ghostty
          101   100   101   501 alice  /opt/homebrew/bin/node /tmp/app/node_modules/.bin/vite --port 3000
          202     1   202   501 alice  /System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter
          300     1   300   501 alice  /Applications/CodeEditor.app/Contents/MacOS/CodeEditor
          303   300   300   501 alice  /Users/alice/.cache/uv/bin/python /Users/alice/.cache/uv/bin/example-mcp
          404     1   404   501 alice  /Applications/Journal.app/Contents/MacOS/Journal
        """
        let cwdOutput = """
        p303
        n/Users/alice/Developer
        p404
        n/Users/alice/Library/Containers/com.example.Journal/Data
        """

        let runner = MockCommandRunner(responses: [
            "/usr/sbin/lsof -nP -iTCP -sTCP:LISTEN -F pcuLn": CommandResult(exitCode: 0, stdout: lsofOutput, stderr: ""),
            "/bin/ps": CommandResult(exitCode: 0, stdout: psOutput, stderr: ""),
            "/usr/sbin/lsof -a -d cwd": CommandResult(exitCode: 0, stdout: cwdOutput, stderr: ""),
        ])

        let enricher = ProcessEnricher(runner: runner, currentUID: 501)
        let scanner = PortScanner(runner: runner, enricher: enricher)

        let allPorts = try scanner.scan(includeSystem: true)
        XCTAssertEqual(allPorts.count, 4)

        let vitePort = allPorts.first { $0.port == 3000 }
        XCTAssertEqual(vitePort?.category, .dev)
        XCTAssertEqual(vitePort?.launchedViaApp, "Ghostty")
        XCTAssertEqual(vitePort?.displayTitle, "vite")
        XCTAssertNil(vitePort?.processGroupLeaderApp)
        XCTAssertTrue(vitePort?.canStopProcessGroup == true)

        let systemPort = allPorts.first { $0.port == 7000 }
        XCTAssertEqual(systemPort?.category, .system)
        XCTAssertTrue(systemPort?.isSystemProcess == true)

        let journalPort = allPorts.first { $0.port == 46530 }
        XCTAssertEqual(journalPort?.category, .app)
        XCTAssertEqual(journalPort?.displayTitle, "Journal")
        XCTAssertEqual(journalPort?.appBundlePath, "/Applications/Journal.app")
        // The app leads its own group, so a group stop stays within the process the user chose.
        XCTAssertNil(journalPort?.processGroupLeaderApp)
        XCTAssertTrue(journalPort?.canStopProcessGroup == true)

        let mcpPort = allPorts.first { $0.port == 53596 }
        XCTAssertEqual(mcpPort?.category, .app)
        XCTAssertEqual(mcpPort?.displayTitle, "example-mcp")
        XCTAssertEqual(mcpPort?.launchedViaApp, "CodeEditor")
        XCTAssertTrue(mcpPort?.displaySubtitle.contains("via CodeEditor") == true)
        // The helper shares CodeEditor's process group, so a group stop would quit the app.
        XCTAssertEqual(mcpPort?.processGroupLeaderApp, "CodeEditor")
        XCTAssertFalse(mcpPort?.canStopProcessGroup ?? true)
    }
}
