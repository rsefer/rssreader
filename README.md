# Reader

Reader is a SwiftUI app for iPhone, iPad and Mac that reads your [FreshRSS](https://freshrss.org) feeds. It pairs a fast list with a
two-pane reading view, works from the last sync when the server is out of reach, and keeps read state in step with the server.

![Reader on the Mac](screenshots/mac-light-feed.png)

## Features

**Reading**
- Two panes on the Mac, iPad and open iPhone Duo; a pushed article on iPhone.
- Each article opens as the original **Web** page, a clean **Reader** view (Mozilla Readability), or an **AI Summary**. AI Summary uses
  Apple's on-device model where Apple Intelligence is available, is cached while the article is open, and may contain mistakes. With
  "Always open articles in a browser" on, choose Open in App in AI Summary to load the page in the app first.
- Open in browser, share, copy link, and Remove Paywalls from the article toolbar.

**Your list**
- **New**, **Today** and **Archive**, or a single feed or folder from the title menu. Choosing a feed or folder asks the server for it,
  so Archive reaches its older articles (up to 1,000 per feed). In New, feeds with nothing unread are hidden.
- Feeds are grouped by their FreshRSS category; "All in <folder>" reads a whole folder.
- Search the loaded articles by title, feed and author.
- Mark read or unread by opening, swipe (iPhone), context menu, or Mark All as Read or Unread (scoped to what the list shows, with undo).
- **Skipped** articles: unread articles you scroll past get a grey ring instead of the unread dot. They stay unread until opened or
  marked read. The rings sync between your devices through the app's private CloudKit database and are reconciled later when iCloud is
  unavailable.

**Always there**
- Each sync is saved on the device, so Reader opens on the last New, Today or Archive list (with its read state) even offline.
  Archive keeps the newest 300 articles offline; with a feed chosen and no connection, the saved full list is filtered on the device.
  Reads made offline are queued and sent when the server answers.
- Reader refreshes on a timer while it is open (the Mac keeps going behind other windows) and when you switch back to it after more
  than five minutes, or the interval if shorter. On iPhone and iPad, iOS also wakes it now and then to sync in the background; how
  often is iOS's call, and Reader sets no badge and sends no notifications. Settings has the interval and an off switch.
- Reader goes easy on the network: in Low Data Mode no thumbnails are downloaded, Techmeme pages are fetched only for articles on
  screen (not on cellular, in Low Power Mode or in the background), and Reader view skips what it won't show while reading a page.
- Server address and username sync through iCloud; the password lives in the Keychain (and iCloud Keychain, where available).

**Save for later**
- [Karakeep](#karakeep): save an article's link to your Karakeep server from the article actions or its context menu.

**Settings**
- Thumbnails (article image or site favicon, size, aspect ratio), when to open articles in a browser, auto refresh, Karakeep, and
  the app icon (System, Light or Dark).

## Keyboard shortcuts (Mac)

| Keys | Action |
| --- | --- |
| J / Down, K / Up | Next / previous article (when you are not typing in a field) |
| ⌘B | Show or hide the article list (also iPad; on the Mac a hidden list leaves a strip of icons) |
| ⌘K | Search articles |
| ⌘1, ⌘2, ⌘3 | New, Today, Archive |
| ⌘R | Sync now |
| ⌘⇧O or ⌘↩ | Open the article in your browser |

## Karakeep

In Settings > Karakeep, enter your server's base URL and an API key created in Karakeep Settings > API Keys, then select Save. The API
key is stored in this device's Keychain; the server URL is stored locally. Disconnect removes both from the device.

Use Save to Karakeep in article actions (More Actions on iPhone) or an article's context menu to save its original URL and title. A
toast shows progress and confirms new or existing bookmarks. Saving does not change the article's read status. Open in Karakeep opens
the native app's main screen when installed (avoiding deep links that lack back navigation); otherwise it opens the bookmark in your
browser. The native app must be signed in to the same Karakeep account.

## Install and develop

Reader is built from source for macOS 27 and iOS / iPadOS 27 (there is no App Store build). From a checkout:

```sh
make install-mac          # Release build into /Applications
cp .env.example .env      # then set DEVICE_ID (make devices) and SIMULATOR_ID (make simulators)
make install-iphone       # a paired iPhone
make install-simulator    # the development simulator
```

`make install-mac` needs `sdc-update`, the helper from [app-utils](https://github.com/SeferDesign/app-utils) (`make install TEAM=<team id>` there).

- [docs/installing.md](docs/installing.md): macOS, iPhone, and installing away from home over Tailscale.
- [docs/development.md](docs/development.md): make targets, the simulator loop, tests, CI, icons, demo mode and screenshots.
- [AGENTS.md](AGENTS.md): conventions for coding agents and contributors.

Open Settings (⌘, on the Mac) and enter your FreshRSS server, username and password. The server address can be a host like
`rss.example.com` or a full URL; plain `http://` is accepted only for local-network hosts, and FreshRSS must have its Google Reader-compatible API enabled (Administration → Authentication).
To look around without an account, launch with `-demo-data` (see development.md).
