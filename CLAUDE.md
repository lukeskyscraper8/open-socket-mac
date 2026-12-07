# Open Socket

Native macOS menu bar app and CLI for viewing, identifying, opening, and safely stopping local listening TCP ports. Built with SwiftPM and zero third-party dependencies.

## Commands

- Run tests: `swift test`
- List ports (CLI): `swift run open-socket list` (or `--json`, `--all`)
- Stop a port (CLI): `swift run open-socket stop <port> [--pid <pid>] [--force] [--group]`
- Build `.app` bundle: `./scripts/build-app.sh` (outputs `build/Open Socket.app`)
- Verify signature: `codesign --verify --strict "build/Open Socket.app"`

## Architecture

- `Sources/OpenSocketCore/`: Pure Swift core (`Models`, `CommandRunner`, `LsofParser`, `ProcessEnricher`, `PortScanner`, `ProcessTerminator`, `PreferencesStore`). All process/filesystem calls are abstracted behind `CommandRunner` so parser and terminator logic can be tested with synthetic fixtures.
- `Sources/OpenSocketCLI/`: Headless CLI entry point (`open-socket`) used for scripting and slice done checks.
- `Sources/OpenSocketApp/`: SwiftUI `MenuBarExtra` app (`OpenSocketApp`, `OpenSocketViewModel`, `PortListView`, `LaunchAtLoginManager`). Scans on-demand when the popover opens, with no background polling timer.
- `Tests/OpenSocketCoreTests/`: Unit tests using synthetic fixtures and temporary directories.

## Conventions

- Use British English (English UK) in all prose, comments, and UI copy.
- Keep `LSUIElement = true` in the app's `Info.plist` so it runs as a menu bar utility without a Dock icon.
- Build to `build/` only. Never modify `/Applications/Port Manager.app`: it is an unrelated third-party app.
