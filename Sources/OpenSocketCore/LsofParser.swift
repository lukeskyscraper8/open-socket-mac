import Foundation

/// Parses machine-readable `lsof -nP -iTCP -sTCP:LISTEN -F pcuLn` output into deduplicated socket entries.
public enum LsofParser {
    private struct SocketKey: Hashable {
        let pid: Int32
        let port: Int
    }

    private struct MutableSocket {
        let pid: Int32
        var command: String
        var uid: UInt32?
        var user: String
        var addresses: Set<String>
        let port: Int
    }

    /// Parses `lsof -F pcuLn` stdout and deduplicates dual-stack sockets sharing the same `(pid, port)`.
    public static func parse(_ output: String) -> [RawSocketEntry] {
        var currentPID: Int32?
        var currentCommand = ""
        var currentUID: UInt32?
        var currentUser = ""

        var grouped: [SocketKey: MutableSocket] = [:]

        for rawLine in output.split(whereSeparator: \.isNewline) {
            guard let tag = rawLine.first else { continue }
            let value = String(rawLine.dropFirst())

            switch tag {
            case "p":
                if let pid = Int32(value) {
                    currentPID = pid
                    currentCommand = ""
                    currentUID = nil
                    currentUser = ""
                } else {
                    currentPID = nil
                }
            case "c":
                currentCommand = value
            case "u":
                currentUID = UInt32(value)
            case "L":
                currentUser = value
            case "n":
                guard let pid = currentPID,
                      let (address, port) = parseEndpoint(value)
                else {
                    continue
                }

                let key = SocketKey(pid: pid, port: port)
                if var existing = grouped[key] {
                    existing.addresses.insert(address)
                    if existing.command.isEmpty && !currentCommand.isEmpty {
                        existing.command = currentCommand
                    }
                    if existing.user.isEmpty && !currentUser.isEmpty {
                        existing.user = currentUser
                    }
                    if existing.uid == nil {
                        existing.uid = currentUID
                    }
                    grouped[key] = existing
                } else {
                    grouped[key] = MutableSocket(
                        pid: pid,
                        command: currentCommand,
                        uid: currentUID,
                        user: currentUser,
                        addresses: [address],
                        port: port
                    )
                }
            default:
                continue
            }
        }

        return grouped.values
            .map { item in
                RawSocketEntry(
                    pid: item.pid,
                    command: item.command,
                    uid: item.uid,
                    user: item.user,
                    addresses: item.addresses.sorted(),
                    port: item.port
                )
            }
            .sorted { lhs, rhs in
                if lhs.port != rhs.port { return lhs.port < rhs.port }
                return lhs.pid < rhs.pid
            }
    }

    /// Parses an `lsof` network name such as `127.0.0.1:3000`, `[::1]:3000`, or `*:8080`.
    public static func parseEndpoint(_ endpoint: String) -> (address: String, port: Int)? {
        guard let colonIndex = endpoint.lastIndex(of: ":") else {
            return nil
        }

        let portString = endpoint[endpoint.index(after: colonIndex)...]
        guard let port = Int(portString), (1...65535).contains(port) else {
            return nil
        }

        var address = String(endpoint[..<colonIndex])
        if address.hasPrefix("[") && address.hasSuffix("]") && address.count >= 2 {
            address = String(address.dropFirst().dropLast())
        }
        if address.isEmpty {
            address = "*"
        }

        return (address, port)
    }
}
