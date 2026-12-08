<div align="center">

<h1>Open Socket</h1>

<p><strong>When you need someone to open a socket, this closes them.</strong></p>

<p>A lightweight macOS menu bar utility and CLI for seeing which local TCP ports are listening, identifying what owns them, and stopping them safely.</p>

<br/>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/preview-dark.svg">
  <img alt="Open Socket menu bar popover showing Dev Servers, Apps &amp; Helpers, and an expanded port inspector" src="docs/preview-light.svg" width="760">
</picture>

</div>

<br/>

## Why Open Socket

Instead of a wall of identical `node` and `python3` rows, Open Socket inspects each listener's working directory, git repository, script arguments, and parent `.app` chain so you can tell your dev servers apart at a glance.

- **Real project and app attribution:** Labels listeners by git repository, worktree, branch, script (`vite`, `next`, `http.server`), or owning `.app` bundle with its native icon, and separates **Dev Servers** from **Apps & Helpers**.
- **Zero background polling:** Scans only when you open the menu bar popover or press `⌘R`.
- **Two-stage safe stopping:** Sends `SIGTERM` first, then offers `SIGKILL` inline if the process is still running after two seconds.
- **Process-group protection:** Stops whole process groups for dev watchers that respawn children, while refusing group stops when a different `.app` leads the group.

## Quick start

```sh
git clone https://github.com/lukeskyscraper8/open-socket-mac.git
cd open-socket-mac
./scripts/build-app.sh
open "build/Open Socket.app"
```

The build script compiles a release binary, bundles `build/Open Socket.app`, and signs it ad hoc. Because it is not signed with a Developer ID or notarised, build it locally rather than downloading a prebuilt copy.

To build a distributable `.dmg` (drag to `/Applications`) or `.pkg` installer (for example, to attach to a GitHub Release):

```sh
./scripts/build-dmg.sh
# Or with notarisation + stapling:
NOTARY_PROFILE="open-socket-notary" ./scripts/build-dmg.sh
# Or as a .pkg installer:
./scripts/build-pkg.sh
```

These output `build/Open-Socket-1.0.0.dmg` and `build/Open-Socket-1.0.0.pkg` (macOS 14.0+). If `NOTARY_PROFILE` (or `DEVELOPER_ID_INSTALLER` for `.pkg`) is unset, recipients on other Macs will need to use right-click → **Open** (or approve it in **System Settings → Privacy & Security**).

## Command line

Every core capability is exposed through the `open-socket` CLI:

| Command | Purpose |
| :--- | :--- |
| `swift run open-socket list` | List dev servers and apps |
| `swift run open-socket list --all` | Include macOS system listeners |
| `swift run open-socket list --json` | Machine-readable JSON output |
| `swift run open-socket stop 3000` | Send `SIGTERM` to the listener on port `3000` |
| `swift run open-socket stop 3000 --force` | Escalate to `SIGKILL` if `SIGTERM` is ignored |
| `swift run open-socket stop 3000 --group` | Stop the entire process group |
| `swift run open-socket stop 3000 --pid 12345` | Target a specific PID when multiple listeners share a port |

## Safety

Open Socket only signals processes owned by the current user. It refuses PID `1`, itself, and anything owned by another user or `root`, has no privileged helper, and never invokes `sudo`.

## Requirements & development

- **macOS 14 Sonoma** or later
- **Xcode** with a Swift 6 toolchain (developed and tested with Swift 6.4)
- **Zero third-party dependencies**

```sh
swift test
```

The core library (`Sources/OpenSocketCore`) runs `lsof` and `ps` behind a `CommandRunner` protocol, so parsing, attribution, and termination are tested against synthetic fixtures without touching live processes.

## Credits

Built with help from Gemini Neon in Antigravity.

## Licence

MIT. See [LICENSE](LICENSE).
