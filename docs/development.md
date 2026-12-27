# Developing Reader

Conventions for people and coding agents are in [`AGENTS.md`](../AGENTS.md). To install the app on a Mac or iPhone, see
[installing.md](installing.md).

## Make targets

`make` lists every command. The ones used while developing:

| Command | Action |
| --- | --- |
| `make dev` | Watch edits, rebuild, and relaunch in the development simulator |
| `make install-simulator` | Build, install, and launch in the development simulator, slimmed with simslim (`SLIM_SIMULATOR=0` skips slimming) |
| `make simulators` / `make devices` | List simulators / physical devices and their identifiers |
| `make build-mac` / `make build-ios` | Build Debug for macOS / the iOS Simulator without signing or installing |
| `make check` | Check installer shell syntax, brand literals (no colour or SF Symbol literals) and patch whitespace |
| `make format` | Format the Swift sources with `swift-format` from Xcode |
| `make test`, `test-unit`, `test-ios`, `test-feed`, `test-summary`, `test-dev` | See [Testing](#testing) |
| `make screenshots` | Capture demo-mode screenshots (see [Demo mode and screenshots](#demo-mode-and-screenshots)) |

Installing on a Mac or iPhone (`make install`, `install-mac`, `install-iphone`, `send-iphone`, `tailnet-*`) is in
[installing.md](installing.md). `make install` exits unsuccessfully if either installation fails. Each build shows one line
(`Building ...: done`); a failure prints the compiler errors and the path of the full log in `build/logs`.

## Simulator and the development loop

No signing credentials, physical device, or installation into `/Applications`
is needed. Pick an available iPhone or iPad simulator:

```sh
make simulators
make install-simulator SIMULATOR_ID=<UDID>
```

The installer uses ad-hoc signing so iCloud/KVS entitlements remain available;
an entirely unsigned simulator build would crash during service initialization.

Remember your development simulator with `SIMULATOR_ID=<UDID>` in `.env`.
Command-line `SIMULATOR_ID` overrides it.
You can then use `make install-simulator` without specifying a device.

`install-simulator` builds for that simulator, boots it if necessary, installs the app, opens Simulator (or DeviceHub in newer Xcode
installations; `OPEN_SIMULATOR=0` leaves it closed), and launches the new build. Later runs keep the app's data and replace only Reader's running process. Build products
go into `build/ios-simulator`. Simulator installation is separate from `make install`, which targets macOS and the real iPhone.

For the continuous development loop:

```sh
make dev
```

It deploys immediately, then watches app sources, resources, shared Xcode
configuration, installer changes, and `.env`. After one second of
quiet following edits, it incrementally rebuilds and relaunches the app.
Builds run serially; changes made during a build trigger another build afterward.
Failures are shown in the terminal and `build/dev-simulator.log`; the watcher
waits for another edit rather than repeatedly retrying a broken build. A failed
build does not replace the last installed app. Ctrl-C stops watching.

The watcher needs Python 3 and no additional packages. It slims the
selected simulator on its first build; later edits only re-verify that slimming.
Avoid running a second simulator build on this checkout while it is watching.
Coding agents deploy app changes here rather than to real devices (see `AGENTS.md`).

### simslim

[simslim](https://github.com/MobAI-App/simslim) reduces simulator resource usage
by disabling background services. Simulator installs (`make install-simulator`,
`make dev`) slim the selected simulator by default and need it installed:

```sh
brew install mobai-app/tap/simslim
```

Prefer a dedicated clone rather than changing a simulator used by other projects:

```sh
simslim clone <source-UDID> "Reader"
make simulators   # put the clone's UDID in .env as SIMULATOR_ID
make install-simulator
```

The first install applies slimming without rebooting and verifies the profile and required
services before installing; later installs only re-verify it. It keeps the `icloud`, `web`, and `siri` categories
enabled for iCloud/Keychain, web/universal links, and Intelligence-related
services. Other services are disabled persistently on that simulator only.
Restore its stock services with `simslim off <UDID>`, and set `SLIM_SIMULATOR=0` to stop
re-slimming it. Slimming never erases simulator data or changes the shared runtime.

Inspect the selected simulator with `simslim status <UDID>` or
`simslim measure <UDID>`. Slimming does not give a simulator physical-device
capabilities: Apple Intelligence availability and iCloud behavior still need
real-device verification where applicable.

## Testing

Unit tests live in `rssreaderTests` (Swift Testing, hosted by the app). They cover the FreshRSS client (against a fake transport),
server-URL handling, feed parsing, the service's read and skip bookkeeping, the offline cache, folders and unread counts, refresh
timing, skipped-item merging, the demo server, and the Karakeep client. They never touch the network, Keychain, CloudKit, the disk
cache or your saved settings: the app swaps in inert services when launched as a test host.

```sh
make test-unit   # macOS
make test-ios    # the simulator selected by SIMULATOR_ID in .env
make test        # unit tests plus the standalone checks below
```

These checks stay standalone (in `tests/`) because they open real windows, use the on-device model, or test the scripts:

- `make test-feed` briefly opens a test window and exercises scrolling in a real SwiftUI list: partial visibility, reverse
  scrolling, filtering, and fast jumps.
- `make test-summary` runs the article-summary checks. Add the on-device model with
  `build/checks/article-summary-checks --real-model` afterwards; model-dependent checks are skipped when Apple Intelligence is
  unavailable.
- `make test-dev` checks the simulator watcher and `.env` loading.

Test executables are cached in `build/checks` and rebuilt when their sources change.

### CI and releases

Pull requests run `make check`, `make test-dev` and `make test-unit` in GitHub Actions (`.github/workflows/ci.yml`). A merge to `main`
tags a release with notes and no download (`release.yml`); the Mac app's update line looks for that tag.

## Icons

Icons come from [Lucide](https://lucide.dev) (ISC licence), not SF Symbols. `LucideIcon` (`rssreader/UI/Components/LucideIcon.swift`) lists the
icons in use. To add one, add a case and its name to `icons.txt`, run `make assets` (the brand package builds `rssreader/Lucide.xcassets`
and the accent color; it needs Node), then use `Label("Title", lucide: .name)`, `Button("Title", lucide: .name)` or `LucideIcon.name.view(size:)`.

## Demo mode and screenshots

Launch with the `-demo-data` argument (or `RSSREADER_DEMO=1`) to run the app against
`rssreader/Resources/DemoFeed.json`, a snapshot of real public headlines from NYT, ESPN, BBC,
NPR, WIRED, The Verge and Ars Technica. A fake FreshRSS server (`DemoFeedServer`) answers the
app's API calls in-process, so the full app works, including marking items read, with no
account. Demo mode uses throwaway storage and never touches your saved settings, Keychain, or iCloud.

```sh
python3 scripts/build_demo_feed.py   # refresh the snapshot from the live feeds
xcrun simctl launch --terminate-running-process "$SIMULATOR_ID" com.seferdesign.rssreader -demo-data
```

### Generating screenshots

```sh
make screenshots                                   # everything, into screenshots/
make screenshots ARGS="--devices mac --schemes dark --screens web"
./scripts/screenshots.sh --help
```

`scripts/screenshots.sh` builds the app and captures `<device>-<scheme>-<screen>.png` for the
iPhone Pro, iPhone Duo, and Mac, in light and dark. Screens are `feed` (the list; on Mac the list
beside the article), and `web` (the original page). iPhone and Duo use dedicated
`Screenshots - ...` simulators with a 9:41 status bar, created on first use, so your development
simulator is untouched. The Mac capture needs Screen Recording permission for your terminal and
briefly floats the app window above everything else. If the Mac capture reports "No window appeared", the app launched without coming to the front: bring it to the front while the
script runs (for example with System Events `set frontmost`).

To check the look without opening anything on your screen, `TEST_RUNNER_READER_SNAPSHOTS=/some/dir make test-unit` (or
`make test-ios`) also draws the main window with a made-up feed, light and dark, into that folder (`SnapshotTests`). On the
Mac the tests run without a window of the app's own.

In demo mode the app also accepts `-demo-screen feed|web`, `-demo-item <n|host>`, and
`-demo-appearance light|dark` (see `DemoScreenshotConfig.swift`) to open a specific screen.
Web captures load the live article, so they change as the publisher's page does. They open the
first Apple Newsroom (`apple.com`) article, since its pages are free of paywalls, popups, and ads (which
leave blank gaps if your network blocks them). The page has no dark theme, so dark-mode web shots show
a light article inside the dark app. Pass `--item <index|host>` to pick another article.
The `duo-open` capture folds the Duo with the `agent-device` CLI, which must be on your `PATH`
(or set `AGENT_DEVICE`); without it that device is skipped.
