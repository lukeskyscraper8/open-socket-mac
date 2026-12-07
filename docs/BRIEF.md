# Open Socket: Brief

- **Goal:** View, identify (by project/repo and command, not just `node`), open, and cleanly stop local listening TCP ports from the macOS menu bar with zero idle polling and no third-party dependencies.
- **Out of scope (v1):** UDP sockets and outbound connections; killing root/system processes via `sudo` or a privileged helper; Docker/SSH remote tunnel introspection; Sparkle auto-updates or notarised distribution.
- **Shape:** a SwiftPM multi-target package (`Core` library, CLI and tests) behind a minimal menu bar utility, using `SMAppService.mainApp` for Launch at Login.

## Design decisions

1. **App location:** Build to `build/Open Socket.app`; never overwrite an installed copy in `/Applications`.
2. **Process termination behaviour:** Default Stop sends `SIGTERM` to the listening PID (offering Force Kill / `SIGKILL` if it does not exit within 2s), plus a secondary "Stop process group" action for dev watchers (`pnpm dev` / `turbo`) that otherwise respawn.
3. **System / Apple ports:** Hide macOS system/root listeners by default behind a one-click "Show system ports" toggle.
4. **Menu bar icon style:** Minimal SF Symbol icon (`network`) with an optional active-dev-port count badge.

## Slices

### S1: Headless port scanner & CLI seam
Proves: Enumerates listening TCP ports (`IPv4`/`IPv6`, deduplicating dual-stack sockets) and enriches each with process name, command line, working directory, and git repo/worktree name.
Done check: Start an ephemeral listener inside a temp git repo, run `swift run open-socket list --json`, verify exact port/PID/command/repo appear, then stop it and verify it disappears; plus `swift test` on synthetic parser fixtures.
Needs: none
Status: proved 2026-12-07

### S2: Safe termination (`SIGTERM` → `SIGKILL` fallback + process-group stop)
Proves: Safely stops user-owned listening PIDs (refusing system/root PIDs), escalates to `SIGKILL` only on timeout/request, and confirms the port is released.
Done check: Test against both a normal listener and a `SIGTERM`-trapping listener via `swift run open-socket stop`, confirming clean exit, force fallback, and freed port.
Needs: S1
Status: proved 2026-12-07

### S3: Native SwiftUI menu bar app (`OpenSocketApp`) & `.app` bundle
Proves: On-demand scan when the menu opens, repo-labelled port rows, search/filter, hide-system toggle, open in browser (`http://localhost:<port>`), copy URL/PID, and stop / force-stop actions.
Done check: Build `build/Open Socket.app`, launch it, spin up a real listener, verify it appears with repo + port in the popover, click Stop, and confirm the process exits and disappears.
Needs: S1, S2
Status: proved 2026-12-07

### S4: Persistence & `SMAppService` Launch at Login
Proves: Pinned ports, ignored ports, and view toggles persist across relaunch, and Launch at Login works via `SMAppService.mainApp`.
Done check: Pin a port and toggle settings, quit and relaunch `build/Open Socket.app`, verify state persists and `SMAppService` status updates cleanly.
Needs: S3
Status: proved 2026-12-07

### S5: App & parent-process attribution, row inspector, sectioned list, and hide-by-app
Proves: Resolves enclosing `.app` bundles and parent PID origins (so editor language servers, Python MCP helpers and sandboxed app containers get meaningful titles), displays real app icons, groups Dev Servers vs Apps & Helpers, adds a click-to-expand row inspector, and supports hiding by app/process name.
Done check: `swift test` passes all unit tests, live `open-socket list --json` attributes app-owned and app-launched listeners cleanly, and the built app launches and runs cleanly.
Needs: S4
Status: proved 2026-12-07
