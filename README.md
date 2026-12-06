# Nightdeck

Nightdeck is a native macOS player for BluOS. Version 1.1.0 talks to a player over HTTP on port 11000, the same local API as [bluplay](https://github.com/fredrikspang-sys/bluplay).

The goal is a small footprint and simplicity. The app bundle is about 4.6 MB, and the release zip is about 2.3 MB. There is no telemetry and no account. It talks to the player on the local network. Nightdeck plays the local library and the streaming services the player is signed in to.

## Screenshots

![Now playing](docs/now-playing.png)

![Library](docs/library.png)

![Streaming](docs/streaming.png)

## Download and install

Install with Homebrew:

```sh
brew install --cask fredrikspang-sys/tap/nightdeck
```

Or download `Nightdeck-1.1.0-macOS.zip` from [Releases](https://github.com/fredrikspang-sys/nightdeck/releases), unzip it and move `Nightdeck.app` to Applications.

The app is ad-hoc signed and not notarized, so macOS blocks it the first time. Right-click `Nightdeck.app` and choose Open, then confirm. On newer macOS versions you may need to allow it under System Settings > Privacy & Security instead. You can also remove the quarantine flag in Terminal:

```sh
xattr -dr com.apple.quarantine /Applications/Nightdeck.app
```

## Requirements

- macOS 14 or later

## Build from source

Building needs the Swift 6 Command Line Tools. No Xcode and no third-party packages.

```sh
swift build -c release
scripts/make-app.sh
open build/Nightdeck.app
```

`scripts/make-app.sh` builds with `-Osize` and dead-strips, then assembles `build/Nightdeck.app` (bundle id `no.spang.nightdeck`) and ad-hoc signs it.

No player is selected until you pick one. The window header and the menu bar list players found with Bonjour (`_musc._tcp`, `_musp._tcp`, `_musz._tcp`) plus addresses you save as `host` or `host:port`. Settings can connect to a host directly. Port 11000 is the BluOS default. Choosing a player is what switches the connection.

The player you are controlling is the group master. Group and Ungroup add or remove another player. Now playing shows the group, for example `+ Kitchen`.

Buttons send real commands to the selected player. Play, pause, skip, volume, and queue changes are not read-only.

## Features

- Now playing: cover art, title, artist, album, seek, play/pause, previous, next, volume, shuffle, repeat
- Library browse (artists, albums, tracks) and search, paged as the player pages
- Queue: play, reorder, remove, clear, add an album or track, play now
- Streaming services the player is signed in to (YouTube Music, Qobuz, TIDAL, TuneIn, …)
- Saved playlists and presets
- Sleep timer with a volume fade, then pause or stop
- Media keys and Now Playing in Control Center
- Optional menu-bar controls
- Several players, and sync groups on the active player
- Music library shares: Settings → Music Library adds or removes the player's network shares and can reindex the library. BluOS sends share passwords unencrypted on your local network. Nightdeck does not store them; the player never returns them, so changing a login means removing the share and adding it again.
- Long-poll of `/Status` (etag and timeout). The progress bar moves locally between updates

## Disclaimer

Nightdeck is an independent project. It is not affiliated with, endorsed by, or supported by Bluesound, NAD Electronics, or Lenbrook Industries. BluOS, Bluesound, and NAD are trademarks of their respective owners. Nightdeck uses the player's local HTTP API. Use it at your own risk.

## License

MIT. See [LICENSE](LICENSE).
