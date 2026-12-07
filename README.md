# Open Socket

When you need someone to open a socket, this closes them.

A small macOS menu bar app and command-line tool for seeing which local TCP ports are listening, working out what owns them, and stopping them safely.

Instead of a wall of `node` and `python3` entries, each port is labelled with the project or git worktree it was started from, the script or app behind it, and the app that launched it. There is no background polling: the app scans only when you open the menu.

## Features

- Lists listening TCP ports (IPv4 and IPv6, with dual-stack sockets merged) and groups them into dev servers, apps and helpers, and system listeners.
- Names each port by git repository and branch, script (`vite`, `http.server`), or owning `.app` bundle, with its icon.
- Opens `http://localhost:<port>` in your browser, and copies the URL, PID or command line.
- Stops a process with `SIGTERM`, then offers `SIGKILL` if it has not exited after two seconds.
- Stops a whole process group, for dev watchers that respawn their children. It is not offered when a different app process leads the group, so it never quits an app whose helper happens to own the port.
- Pins ports, hides ports or apps, hides system listeners by default, and can launch at login.

## Safety

Open Socket only signals processes owned by the current user. It refuses PID 1, itself, and anything owned by another user or by root, and it has no privileged helper and never uses `sudo`.

## Requirements

- macOS 14 Sonoma or later
- Xcode with a Swift 6 toolchain to build from source (developed and tested with Swift 6.4)

No third-party dependencies.

## Build and run

```sh
git clone https://github.com/lukeskyscraper8/open-socket-mac.git
cd open-socket-mac
./scripts/build-app.sh
open "build/Open Socket.app"
```

The script builds a release binary, wraps it in an app bundle at `build/Open Socket.app` and signs it ad hoc. It is not signed with a Developer ID or notarised, so build it yourself rather than downloading a prebuilt copy.

## Command line

```sh
swift run open-socket list            # dev servers and apps
swift run open-socket list --all      # include system listeners
swift run open-socket list --json     # machine-readable output
swift run open-socket stop 3000       # SIGTERM the process on port 3000
swift run open-socket stop 3000 --force           # escalate to SIGKILL if needed
swift run open-socket stop 3000 --group           # stop the whole process group
swift run open-socket stop 3000 --pid 12345       # choose one of several listeners
```

## Development

```sh
swift test
```

The core library (`Sources/OpenSocketCore`) runs every system command (`lsof`, `ps`) through a `CommandRunner` protocol, so parsing, attribution and termination are tested against synthetic fixtures without touching real processes.

## Credits

Built with help from Gemini Neon and Claude.

## Licence

MIT. See [LICENSE](LICENSE).
