# Installing Reader

Reader is installed from source with `make`; there is no App Store build. Run `make` to list every command. The development
loop (simulator, tests, screenshots) is in [development.md](development.md).

## macOS

From the repository root:

```sh
make install-mac
```

The script builds the Release app with incremental Swift compilation into `build/release`
(so repeat installs only recompile what changed), asks a running copy to quit (it is never
killed; if it stays open the install stops and leaves the old copy alone), installs into
`/Applications`, and opens the app. Run `./scripts/install_mac.sh --help` for configuration and destination options.

**Updates (Mac).** The foot of the sidebar shows the release and offers newer ones. Updating runs [sdc-update](https://github.com/SeferDesign/app-utils), installed once per Mac: it pulls this checkout's default branch and runs `make install-mac`. Run that yourself once after installing the helper, to register the checkout.

## Local configuration (`.env`)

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

## iPhone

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

### Away from home: install over Tailscale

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

### Away from home: send a build over Tailscale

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
