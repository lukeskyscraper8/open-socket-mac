import XCTest
@testable import OpenSocketCore

private struct StubCommandRunner: CommandRunner {
    let lsofStdout: String
    let psStdout: String

    func run(executable: String, arguments: [String]) throws -> CommandResult {
        if executable == "/usr/sbin/lsof" && arguments.contains("-sTCP:LISTEN") {
            return CommandResult(exitCode: 0, stdout: lsofStdout, stderr: "")
        }
        if executable == "/bin/ps" {
            return CommandResult(exitCode: 0, stdout: psStdout, stderr: "")
        }
        return CommandResult(exitCode: 0, stdout: "", stderr: "")
    }
}

private final class StubSignaller: ProcessSignaller, @unchecked Sendable {
    let currentUID: UInt32 = 501
    let currentPID: Int32 = 4242
    let currentPGID: Int32 = 4242
    var sentSignals: [(signal: Int32, target: Int32)] = []
    var aliveAfterTerm = false

    func sendSignal(_ signal: Int32, toTarget target: Int32) -> Int32 {
        sentSignals.append((signal, target))
        return 0
    }

    func isProcessAlive(pid: Int32) -> Bool {
        if sentSignals.contains(where: { $0.signal == SIGKILL }) {
            return false
        }
        return aliveAfterTerm
    }
}

final class ProcessTerminatorTests: XCTestCase {
    func testRefusesPID1SelfAndNonOwned() {
        let lsof = """
        p1
        claunchd
        u0
        Lroot
        n*:80
        p4242
        copen-socket
        u501
        Lalice
        n127.0.0.1:9999
        p7777
        cpostgres
        u502
        Lother
        n127.0.0.1:5432
        """
        let ps = """
            1     0     1     0 root     /sbin/launchd
         4242     1  4242   501 alice  /tmp/open-socket
         7777     1  7777   502 other    /usr/local/bin/postgres
        """
        let runner = StubCommandRunner(lsofStdout: lsof, psStdout: ps)
        let enricher = ProcessEnricher(runner: runner, currentUID: 501)
        let scanner = PortScanner(runner: runner, enricher: enricher)
        let signaller = StubSignaller()
        let terminator = ProcessTerminator(scanner: scanner, signaller: signaller)

        if case .refused = terminator.stop(port: 80) {} else {
            XCTFail("Expected refusal for PID 1")
        }
        if case .refused = terminator.stop(port: 9999) {} else {
            XCTFail("Expected refusal for self PID")
        }
        if case .refused = terminator.stop(port: 5432) {} else {
            XCTFail("Expected refusal for non-owned PID")
        }
        XCTAssertTrue(signaller.sentSignals.isEmpty)
    }

    func testStillAliveWithoutForceThenForceKills() {
        let lsof = """
        p8888
        cnode
        u501
        Lalice
        n127.0.0.1:3000
        """
        let ps = """
         8888     1  8880   501 alice  /opt/homebrew/bin/node server.js
        """
        let runner = StubCommandRunner(lsofStdout: lsof, psStdout: ps)
        let enricher = ProcessEnricher(runner: runner, currentUID: 501)
        let scanner = PortScanner(runner: runner, enricher: enricher)
        let signaller = StubSignaller()
        signaller.aliveAfterTerm = true

        let terminator = ProcessTerminator(scanner: scanner, signaller: signaller)
        let first = terminator.stop(port: 3000, force: false, gracePeriod: 0.05)
        XCTAssertEqual(first, .stillAlive(pid: 8888, port: 3000))

        let forced = terminator.stop(port: 3000, force: true, killProcessGroup: true, gracePeriod: 0.05)
        XCTAssertEqual(forced, .stopped(signal: "SIGKILL"))
        XCTAssertEqual(signaller.sentSignals.last?.signal, SIGKILL)
        XCTAssertEqual(signaller.sentSignals.last?.target, -8880)
    }

    func testRefusesGroupStopWhenGroupIsLedByAnApp() {
        let lsof = """
        p303
        cpython3
        u501
        Lalice
        n127.0.0.1:53596
        """
        let ps = """
          300     1   300   501 alice    /Applications/CodeEditor.app/Contents/MacOS/CodeEditor
          303   300   300   501 alice    /usr/bin/python3 /tmp/example-mcp
        """
        let runner = StubCommandRunner(lsofStdout: lsof, psStdout: ps)
        let enricher = ProcessEnricher(runner: runner, currentUID: 501)
        let scanner = PortScanner(runner: runner, enricher: enricher)
        let signaller = StubSignaller()
        let terminator = ProcessTerminator(scanner: scanner, signaller: signaller)

        let groupResult = terminator.stop(port: 53596, force: true, killProcessGroup: true, gracePeriod: 0.05)
        if case .refused(let reason) = groupResult {
            XCTAssertTrue(reason.contains("CodeEditor"))
        } else {
            XCTFail("Expected refusal for an app-led process group, got \(groupResult)")
        }
        XCTAssertTrue(signaller.sentSignals.isEmpty)

        // A plain stop still targets only the helper's own PID.
        XCTAssertEqual(terminator.stop(port: 53596, gracePeriod: 0.05), .stopped(signal: "SIGTERM"))
        XCTAssertEqual(signaller.sentSignals.map(\.target), [303])
    }

    func testAllowsGroupStopForADevServerGroupLedByAnotherProcess() {
        // A reloader parent leads the group; its child owns the port. The parent runs a
        // Python that lives inside a bundle, which must not be mistaken for an app.
        let lsof = """
        p511
        cPython
        u501
        Lalice
        n127.0.0.1:8000
        """
        let ps = """
          510   100   510   501 alice    /Applications/Xcode.app/Contents/Developer/usr/bin/python3 manage.py runserver
          511   510   510   501 alice    /Applications/Xcode.app/Contents/Developer/usr/bin/python3 manage.py runserver --noreload
        """
        let runner = StubCommandRunner(lsofStdout: lsof, psStdout: ps)
        let enricher = ProcessEnricher(runner: runner, currentUID: 501)
        let scanner = PortScanner(runner: runner, enricher: enricher)
        let signaller = StubSignaller()
        let terminator = ProcessTerminator(scanner: scanner, signaller: signaller)

        XCTAssertEqual(
            terminator.stop(port: 8000, killProcessGroup: true, gracePeriod: 0.05),
            .stopped(signal: "SIGTERM")
        )
        XCTAssertEqual(signaller.sentSignals.map(\.target), [-510])
    }
}
