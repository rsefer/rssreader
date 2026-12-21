# RSS Reader

rssreader is a SwiftUI app for iPhone, iPad, and macOS that connects to FreshRSS and presents your feed items with a two-pane reading workflow, inline content viewing, and read/unread management actions.

Unread articles scrolled past the top of the feed are marked with a grey ring
instead of the unread dot. They remain
unread until opened or explicitly marked read, including with Mark All as Read.
Skipped labels are stored per FreshRSS account and sync between devices through the
app's private CloudKit database when iCloud is available. Local labels remain available
when CloudKit is unavailable and are reconciled on the next successful sync.

Keyboard shortcuts: J / Down Arrow and K / Up Arrow move through the feed list (on the Mac, as long as
you are not typing in a field), and Command-K focuses the search field.

To run the native macOS feed-scrolling regression checks, use `make test-feed`.

The checks briefly open a test window and exercise scrolling in a real SwiftUI
list, including partial visibility, reverse scrolling, filtering, and fast jumps.

On devices with Apple Intelligence available, AI Summary summarizes the article
shown in the in-app Web view using Apple's on-device model. Summaries are cached
in memory while the detail view is open and regenerated if the page content
changes. When articles are set to open in an external browser, select Open in
App in AI Summary to load the page in the app first. Summaries may contain
mistakes.

To run the standalone macOS article-summary checks, use `make test-summary`.

The on-device model check is optional: run `build/checks/article-summary-checks --real-model`
after `make test-summary` to include it. Model-dependent checks are skipped when Apple Intelligence is unavailable.

## Offline reading, folders and background refresh

Each sync is saved to Application Support (`FeedCache`, one file per list and account, excluded from backups), so the app opens on
the last synced New, Today or Archive list, with its read state, even when the server is unreachable. Archive keeps the newest
300 articles. A sync replaces it as soon as the server answers.

The Feeds menu groups feeds by their FreshRSS category. Choose "All in <folder>" to read a whole folder. In New, feeds with
nothing unread are hidden (the server's unread counts decide; they are not shown). Choosing a feed or folder asks the server for
that feed alone, so Archive reaches its older articles (up to 1,000 per feed) instead of filtering the newest 1,000 of everything.
Only the full lists are cached for offline use; with a feed chosen and no connection the cached list is filtered on the device.

Reader refreshes on a timer while it is open (the Mac keeps going behind other windows) and when you switch back to it after more
than five minutes (or the interval, if shorter). On iPhone and iPad, iOS also wakes it now and then (`BackgroundRefresh`, enabled by
`Config/Info-iOS.plist`) to sync; how often is iOS's call, and it never sets a badge or sends a notification. The Keychain items
are readable after the first unlock so this works while the phone is locked.

## Testing

Unit tests live in `rssreaderTests` (Swift Testing, hosted by the app). They cover the
FreshRSS client (against a fake transport), server-URL handling, feed parsing, the
service's read/skip bookkeeping, skipped-item merging, and the Karakeep client.

```sh
make test-unit   # macOS
make test-ios    # the simulator selected by SIMULATOR_ID in .env
make test        # unit tests plus the standalone checks below
```

The tests never touch the network, Keychain, CloudKit, or your saved settings: the
app swaps in inert services when launched as a test host.

The feed-scrolling and article-summary checks below stay standalone because they open
real windows or use the on-device model.

## Icons

Icons come from [Lucide](https://lucide.dev) (ISC licence), not SF Symbols. `LucideIcon` (`rssreader/UI/Components/LucideIcon.swift`) lists the
icons in use; `python3 scripts/lucide_icons.py` vendors the matching SVGs into `rssreader/Lucide.xcassets`. To add one, add a
case and run the script, then use `Label("Title", lucide: .name)`, `Button("Title", lucide: .name)` or `LucideIcon.name.view(size:)`.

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
briefly floats the app window above everything else.

In demo mode the app also accepts `-demo-screen feed|web`, `-demo-item <n|host>`, and
`-demo-appearance light|dark` (see `DemoScreenshotConfig.swift`) to open a specific screen.
Web captures load the live article, so they change as the publisher's page does. They open the
first Apple Newsroom (`apple.com`) article, since its pages are free of paywalls, popups, and ads (which
leave blank gaps if your network blocks them). The page has no dark theme, so dark-mode web shots show
a light article inside the dark app. Pass `--item <index|host>` to pick another article.
The `duo-open` capture folds the Duo with the `agent-device` CLI, which must be on your `PATH`
(or set `AGENT_DEVICE`); without it that device is skipped.

## Karakeep

In Settings > Karakeep, enter your server's base URL and an API key created in
Karakeep Settings > API Keys, then select Save. The API key is stored in
Keychain; the server URL is stored locally.

Use Save to Karakeep in article actions (More Actions on iPhone) or an article's
context menu to save its original URL and title. A dismissible toast shows saving
progress, confirms new or existing bookmarks, and displays errors. Open in
Karakeep opens the native app's main screen when installed, avoiding article
deep links that lack back navigation. Otherwise, it opens the saved bookmark in
your browser. The native app must be connected to the same Karakeep account.
Saving does not change the article's read status. Disconnect removes the stored
connection and API key.

## Make targets

Run `make` or `make help` to list the available commands:

| Command | Action |
| --- | --- |
| `make install` | Install macOS and iPhone side by side (logs in `build/logs`), attempting both even if either fails |
| `make dev` | Watch edits, rebuild, and relaunch in the configured simulator |
| `make install-mac` | Build (incremental), quit the running app, install the Release macOS app, and open it (`OPEN=0` skips opening) |
| `make install-iphone` | Build, install, and launch on each configured iPhone (`DEVICE_ID` may list several, comma-separated) |
| `make send-iphone` / `make send-iphone-stop` | Build the iPhone app and serve an install page on your tailnet, with no cable and no TestFlight; `-stop` ends it |
| `make tailnet-capture PHONE=<name>` | Record the phone's pairing details (phone on the Mac's LAN) |
| `make tailnet-setup` | Install the Tailscale relay LaunchAgent for remote iPhone installs |
| `make tailnet-start` / `tailnet-stop` / `tailnet-status` | Control or inspect the relay |
| `make install-simulator SIMULATOR_ID=<UDID>` | Build, install, and launch on a specific simulator, slimmed with simslim (`SLIM_SIMULATOR=0` skips slimming) |
| `make simulators` | List available simulators and their identifiers |
| `make devices` | List devices and their identifiers |
| `make build-mac` | Build Debug for macOS without signing or installing |
| `make build-ios` | Build Debug for iOS Simulator without installing |
| `make check` | Check installer shell syntax and patch whitespace |
| `make format` | Format the Swift sources with `swift-format` from Xcode |
| `make test` | Run the unit tests and all standalone macOS checks |
| `make test-unit` | Run the unit tests on macOS |
| `make test-ios` | Run the unit tests in the configured simulator |
| `make test-feed` | Run native feed-scrolling checks |
| `make test-summary` | Run article-summary checks without real-model generation |
| `make test-dev` | Run simulator watcher and `.env` loading checks |

`make install` exits unsuccessfully if either installation fails. Each build shows one
line (`Building ...: done`); a failure prints the compiler errors and the path of the full log.

Pull requests run `make check`, `make test-dev`, and a build of the app and unit tests in GitHub
Actions (`.github/workflows/ci.yml`). Its macOS runners are older than the app's target, so they
cannot run the tests: run `make test-unit` locally. A merge to `main` publishes an unsigned Apple silicon release (`release.yml`).

Test executables are cached in `build/checks` and rebuilt when their sources
change. Feed checks briefly open a test window. Summary checks skip
model-dependent cases when Apple Intelligence is unavailable.

## Install on macOS

From the repository root:

```sh
make install-mac
```

The script builds the Release app with incremental Swift compilation into `build/release`
(so repeat installs only recompile what changed), asks a running copy to quit (it is never
killed; if it stays open the install stops and leaves the old copy alone), installs into
`/Applications`, and opens the app. Run `./scripts/install_mac.sh --help` for configuration and destination options.

## Local configuration

Both device installers use the same ignored `.env` file:

```sh
cp .env.example .env
```

Set `DEVICE_ID` from `make devices` and `SIMULATOR_ID` from `make simulators`.
Leave an unused target empty. Use unquoted assignments and optional comments;
the file is parsed as data, never executed. Command-line values override it.
Do not overwrite an existing `.env` when switching targets.

`.env` is git-ignored, so a new git worktree starts without it. The installers link the main
checkout's `.env` into the worktree the first time they need it, and T3 Code runs
`scripts/worktree-setup.sh` when it creates a worktree (`t3.json`). The script never
overwrites a `.env` that is already there; run it by hand any time.

## Install on an iPhone

From the repository root:

```sh
make devices
```

Set `DEVICE_ID=<identifier>` in `.env` using the phone's Identifier from
the device list, without quotes. To install on several devices, separate the
identifiers with commas; an unreachable one is reported and the rest still install. The file is ignored by Git and is read as data,
not executed as shell code.

```sh
make install-iphone
```

The script builds, installs, and launches the Debug app. The phone must be paired
and trusted, unlocked, and have Developer Mode enabled. Xcode must have valid
signing credentials and provisioning for the device. USB and Xcode-paired
wireless devices are supported. Build products go into `build/iphone`.

### Install on an iPhone over Tailscale

`make install-iphone` also works when the phone is on another network, provided
the Mac and phone are on the same tailnet. Xcode only discovers wireless phones
through Bonjour, which does not cross Tailscale, so a small relay on the Mac
re-advertises the phone's pairing record and forwards the connections to its
Tailscale address. The relay only moves bytes; pairing and the developer tunnel
stay end-to-end encrypted. Adapted from
[this skill](https://blog.singleton.io/skills/iphone-tailnet/SKILL.md).

One-time setup:

1. Install Tailscale on both devices and note the phone's name in
   `tailscale status`. Keep Tailscale active on the phone.
2. In Xcode's Devices and Simulators window, check **Connect via network** for
   the phone, and make sure Developer Mode is on.
3. With the phone awake on the **same Wi-Fi as the Mac**, run:

   ```sh
   make tailnet-capture PHONE=<tailscale-name-or-ip>
   make tailnet-setup
   make tailnet-start
   ```

   Capture stores the pairing details, including the phone's `authTag`, in
   `~/.config/iphone-tailnet/device.env` (mode 600, outside the repo). Never
   commit or paste it.

Afterwards, `make install-iphone` works from anywhere, and the relay restarts at
login. Related commands: `make tailnet-status` and `make tailnet-stop`.

Notes:

- The phone must be on **Wi-Fi** (any network) with Tailscale active. On cellular
  only, its pairing port is closed and installs time out;
  `make tailnet-status` reports the port as open or closed.
- If the relay logs `registered <instance> (2)`, the Mac still has a cached
  record for the phone's real advertisement. It expires after a while; start the
  relay after the phone has been away from this LAN for over an hour, or run
  `sudo killall -HUP mDNSResponder` and then `make tailnet-start`.
- The first install after a long absence may fail; the script retries once
  because the relay learns the phone's new tunnel port from the failed attempt.
- "Installed but not launched" means the phone is locked.
- If the phone shows as unavailable, check `make tailnet-status`, open the
  Tailscale app on the phone (iOS can suspend the VPN), and rerun
  `make tailnet-capture` if the phone changed Wi-Fi networks (its `authTag`
  can rotate), then `make tailnet-start`.
- After the phone reboots, connect it by USB to a Mac running Xcode once.
- The relay listens on the Mac's LAN address, so the phone's pairing port is
  reachable by other devices on that network. Use `make tailnet-stop` on
  networks you don't trust.
- Relay logs are in `~/.config/iphone-tailnet/relay.log`.

### Send to an iPhone over Tailscale

`make send-iphone` is the other way to reach a phone away from home, and it needs no cable, pairing or relay. It builds the same Debug
app as `make install-iphone` (signed for development, in `build/ota-derived`, so a rebuild takes seconds) and hands it to
[tailflight](https://github.com/SeferDesign/tailflight), which serves an install page on your tailnet with `tailscale serve` (HTTPS with
a real certificate, tailnet only, never public). On the phone, with Tailscale on, open the address it prints
(`https://<this-mac>.<tailnet>.ts.net:38463`) and tap **Install**. The page shows the app's name and icon, its version, build, when it was
built, and how to install. iOS installs the app over the one already there.

One-time setup: install tailflight with `pipx install git+https://github.com/SeferDesign/tailflight` (or set `TAILFLIGHT` to a
checkout's `bin/tailflight`), turn on **HTTPS Certificates** for your tailnet (admin console, DNS), and make sure the phone is registered
on your developer account (a first `make install-iphone` does that). The Mac has to be awake and online while the phone installs.

It stops serving by itself after `OTA_MINUTES` (10; `0` keeps it up), and each send starts the time again; `make send-iphone-stop` ends
it sooner. `OTA_PORT` (38463; never 443) and `OTA_LOCAL_PORT` (38464) change the ports, and `OTA_BUILD=0 make send-iphone` serves the
last build again (after a restart). `make install-iphone` does this by itself when it cannot reach the phone or the install fails (not
when the build fails); `IPHONE_FALLBACK=0` turns that off. A development profile lasts a year, so the app stops opening then until
you send a new build.

## Install in Simulator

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
Coding agents default to deploying app changes here instead of installing on
real devices, as described in `AGENTS.md`.

The script builds for that simulator, boots it if necessary, installs the app,
opens Simulator (or DeviceHub in newer Xcode installations), and launches the
new build. Subsequent runs preserve app data
and replace only RSS Reader's running process. Build products go into
`build/ios-simulator`. `make install` continues to target macOS and the real
iPhone; simulator installation is separate.

### simslim integration

[simslim](https://github.com/MobAI-App/simslim) reduces simulator resource usage
by disabling background services. Simulator installs (`make install-simulator`,
`make dev`) slim the selected simulator by default and need it installed:

```sh
brew install mobai-app/tap/simslim
```

Prefer a dedicated clone rather than changing a simulator used by other projects:

```sh
simslim clone <source-UDID> "RSS Reader"
make simulators   # put the clone's UDID in .env as SIMULATOR_ID
make install-simulator
```

The first install applies slimming without rebooting and verifies the profile and required
services before installing; later installs only re-verify it. It keeps the `icloud`, `web`, and `siri` categories
enabled for iCloud/Keychain, web/universal links, and Intelligence-related
services. Other services are disabled persistently on that simulator only.
Restore its stock services with `simslim off <UDID>`, and set `SLIM_SIMULATOR=0` to stop
re-slimming it. Neither installer erases
simulator data or changes the shared runtime.

Inspect the selected simulator with `simslim status <UDID>` or
`simslim measure <UDID>`. Slimming does not give a simulator physical-device
capabilities: Apple Intelligence availability and iCloud behavior still need
real-device verification where applicable.
