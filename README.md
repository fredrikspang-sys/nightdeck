# Nightdeck

Nightdeck is a native macOS player for BluOS players on your LAN. It uses the same local HTTP API as [bluplay](https://github.com/fredrikspang-sys/bluplay). Nightdeck plays the local library and the streaming services the player is signed in to (YouTube Music, Qobuz, TIDAL, TuneIn, …).

## Screenshots

![Now playing](docs/now-playing.png)

![Library](docs/library.png)

![Streaming](docs/streaming.png)

## Download and install

Install with Homebrew:

```sh
brew install --cask fredrikspang-sys/tap/nightdeck
```

Or download the zip from [Releases](https://github.com/fredrikspang-sys/nightdeck/releases), unzip it and move `Nightdeck.app` to Applications.

The app is ad-hoc signed and not notarized, so macOS blocks it the first time. Right-click `Nightdeck.app` and choose Open, then confirm. On newer macOS versions you may need to allow it under System Settings > Privacy & Security instead. You can also remove the quarantine flag in Terminal:

```sh
xattr -dr com.apple.quarantine /Applications/Nightdeck.app
```

## Features

- Library browse (artists, albums, tracks) and search; a letter row jumps in the list
- Streaming services with the same sectioned home as the official BluOS app (View all, More)
- Settings → Add service… (or Sign in) opens the player's Music Services page in a browser; the BluOS app is not required
- Settings → Music Library: add or remove the player's network shares and reindex. BluOS sends share passwords unencrypted on the local network. Nightdeck does not store them; the player never returns them, so changing a login means removing the share and adding it again
- Local files play from their own queue under Local Files; add them with File → Open… (⌘O) or by dropping them on the window
- The local queue exists only in Nightdeck, so other BluOS apps only see the song that is playing, and the Mac must be awake with Nightdeck open

## Build

macOS 14 or later, Swift 6 Command Line Tools. No Xcode and no third-party packages.

```sh
swift build -c release
scripts/make-app.sh
open build/Nightdeck.app
```

No player is selected until you pick one in the window header or in Settings.

## Disclaimer

Nightdeck is an independent project. It is not affiliated with, endorsed by, or supported by Bluesound, NAD Electronics, or Lenbrook Industries. BluOS, Bluesound, and NAD are trademarks of their respective owners. Nightdeck uses the player's local HTTP API. Use it at your own risk.

## License

MIT. See [LICENSE](LICENSE).
