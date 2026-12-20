<div align="center">

<img src="Docs/Images/icon.png" width="128" height="128" alt="Melodica app icon">

# Melodica

**Your music, from your own server, on all your Apple devices.**

A native music player for **Plex**, **Jellyfin** and **Navidrome** (or any Subsonic server),
designed in the spirit of Apple Music: for iPhone, iPad, Mac and Apple Watch.

![Platforms](https://img.shields.io/badge/platforms-iOS%20·%20iPadOS%20·%20macOS%20·%20watchOS%2026-black)
![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI%20·%20Liquid%20Glass-0A84FF)
![Languages](https://img.shields.io/badge/languages-14-lightgrey)

</div>

<p align="center">
  <img src="Docs/Images/home.jpg" width="19%" alt="Home">
  <img src="Docs/Images/album.jpg" width="19%" alt="Album page">
  <img src="Docs/Images/player.jpg" width="19%" alt="Now Playing">
  <img src="Docs/Images/artists.jpg" width="19%" alt="Artists">
  <img src="Docs/Images/artist.jpg" width="19%" alt="Artist page">
</p>

---

## Why Melodica

Self-hosted music deserves a player that feels at home on Apple devices. Melodica is written in
Swift and SwiftUI from top to bottom. It has no web views and no cross-platform layer. It has its
own audio engine for gapless, bit-perfect playback. Every page takes its colours from the artwork.

- 🎧 **Lossless first.** FLAC played as it is on the server, gapless, with exact seeking.
- 🎨 **Apple Music feel.** Pages tinted by the cover, zoom transitions, Liquid Glass.
- 🗂️ **Three servers, one app.** Sign in to Plex, Jellyfin and Navidrome and switch between them in a tap.
- ⌚ **Everywhere.** iPhone, iPad, Mac, Apple Watch, widgets, Control Center and Siri.
- 🔒 **Private.** Melodica talks only to your server. There's no account to create and no tracking.

## Features

### 🗄️ Servers

| | Plex | Jellyfin | Navidrome / Subsonic |
|---|:---:|:---:|:---:|
| Sign-in | plex.tv code, no password typed | Quick Connect or password | Password (only a salted token is kept) |
| Browse, search, playlists | ✅ | ✅ | ✅ |
| Lossless streaming | ✅ | ✅ | ✅ |
| Lower qualities (transcoding) | ✅ | ✅ | ✅ |
| Downloads for offline | ✅ | ✅ | ✅ |
| Favourites | ✅ | ✅ | ✅ |
| Star ratings | ✅ | — | ✅ |
| Synced lyrics | ✅ | ✅ | ✅ |
| Volume normalization | ✅ loudness analysis | ✅ | ✅ ReplayGain |
| Listening history & stats | ✅ | ✅ kept on the device | ✅ kept on the device |
| Plays reported to the server | ✅ | ✅ | ✅ scrobbles |
| Apple Watch | ✅ | ✅ | ✅ |

Melodica remembers every server you've signed in to. **Settings ▸ Change Server** switches
between them without signing in again. Downloads, the play queue and the widgets are kept
separate for each server.

### ▶️ Playback

- **Its own audio engine** built on `AVAudioEngine`. It has a native FLAC reader and decoder and streams with HTTP ranges.
- **Gapless playback** and **crossfade**. Seeking is exact, also in streams and downloaded files.
- **Volume normalization** from the server's loudness data (Plex analysis, ReplayGain).
- **Signal path** sheet: the source format, how it reaches you (original, transcoded or downloaded) and the output device.
- Recognizes your **output device** and shows its own symbol: AirPods, AirPods Max (also on USB-C), HomePod and so on.
- **Streaming quality** chosen separately for Wi-Fi and cellular: Lossless, 320, 192 or 128 kbps.
- Now Playing, Lock Screen, Dynamic Island and AirPlay. Remote commands work from headphones and the Watch.

### 🎤 Now Playing

- A player with Apple Music's proportions that **zooms out of the mini player**.
- Backgrounds made from the **artwork palette**: mesh gradient, ultra blur, aurora, solid or black.
- **Synced lyrics** that follow the song, with **on-device translation** through Apple's Translation framework. Artist bios can be translated too.
- A **waveform seek bar** drawn from the track's real loudness, and live **visualizers** (bars, wave, halo).
- Up Next with drag to reorder, shuffle and repeat. Tap the title or the artist to go to the album or the artist.

### 🏠 Home and library

- The Home screen is built from **components** you arrange yourself, 13 kinds in all:
  - featured, recently played and recently added;
  - most played (by week, month, year or all time), favourites, top artists;
  - album of the day, on this day, genre of the day, decade of the day;
  - rediscover, never played and playlists.
- Each component has **its own style**: carousel, Cover Flow, grid, mosaic, list, vinyl, hero or spotlight.
- **Album and artist pages** coloured by their artwork. Artist pages have a hero photo, Top Songs and the discography.
- Library lists **your way**:
  - list, grid or an artwork wall, in three densities;
  - sort by name, artist, year, recently added, recently played, most played or random;
  - filter by favourites, played or never played;
  - a letter index, as in Music.
- **Opens at once** from its cache: the last connection, covers saved on disk and Home shelves ready before the network answers.

### 🎨 Personalization

**Settings ▸ Personalization** changes almost everything:
- **Themes:** presets such as Apple Music, Vinyl, Club, Night and Editorial.
- **Player:** backgrounds, cover shapes (rounded, square, circle, spinning vinyl), seek bars, controls and fonts.
- **App-wide:** the accent colour and the order of the iPhone tab bar.

A live preview shows every change before you keep it.

### ⬇️ Downloads and offline

- Download albums, playlists or single songs, at their **own quality**: Lossless, or a smaller transcode to save space.
- Optionally download over cellular.
- An **offline mode** plays only what's on the device when there's no connection.

### ⌚ Apple Watch

- **Follows the iPhone's server** (Plex, Jellyfin or Navidrome) with no sign-in on the Watch.
- **Streams** over Wi-Fi or cellular, or plays **downloads** without the iPhone. Send albums to the Watch from the iPhone.
- Artists, albums and playlists. A **Digital Crown letter mode** jumps through long lists.
- Starts at once from its own cache of lists and artwork.

### 🧩 Widgets, controls and Siri

- **Home Screen and Lock Screen widgets:** Now Playing, Album of the Day, Recently Played, Top Albums and Favourites. Tapping an album opens it in the app.
- **Control Center controls:** Play/Pause and Shuffle Favourites.
- **App Intents** for Siri and Shortcuts: play, pause, next, previous and shuffle favourites.

### 💻 iPad and Mac

- **iPad:** a library sidebar and a two-column player in landscape.
- **Mac:** a Music-style window, with the player in the toolbar, an immersive Now Playing view and a MiniPlayer.

The Mac app is getting a proper redesign; see the [roadmap](#roadmap).

## Roadmap

**Done**
- [x] Plex: sign-in, server discovery, browsing, search, playlists
- [x] Own audio engine: gapless, exact seeking, crossfade, normalization, signal path
- [x] Apple Music–style redesign: artwork-tinted pages, zoom transitions, new player
- [x] Synced lyrics with on-device translation
- [x] Downloads, offline mode, per-network streaming quality
- [x] Apple Watch app with streaming and downloads
- [x] Personalization: themes, player looks, Home made of components, library layouts
- [x] Widgets, Control Center controls, App Intents
- [x] **Multi-server:** Jellyfin and Navidrome/Subsonic, an onboarding that lets you choose, quick switching, data kept separate per server
- [x] Listening history for Jellyfin and Navidrome, kept on the device (Watch plays included)

**Next**
- [ ] 💻 A Mac app redesigned from scratch
- [ ] 🚗 CarPlay
- [ ] 🔍 Search with filters and recent searches, on every server
- [ ] 🧱 Split `PlexKit` into modules: a shared core plus Plex, Jellyfin and Subsonic
- [x] 🌍 Fourteen languages
- [ ] 🧪 TestFlight beta

**Not planned for now:** radio and "sonic" mixes, Last.fm scrobbling, an equalizer.

## Getting started

**Requirements:** Xcode 26 or later. iOS, iPadOS, macOS and watchOS 26 or later.

1. Clone the repository and open `Melodica.xcodeproj`.
2. In **Signing & Capabilities**, pick your Team for the **Melodica**, **MelodicaWidgets** and **Melodica Watch App** targets.
   A free Personal Team works, but apps then expire after 7 days on a device.
3. If the bundle ID `dev.melodica.Melodica` or the App Group `group.dev.melodica.Melodica` is taken, change them to something of your own.
   Use the same App Group in `Config/Melodica-iOS.entitlements` and `Config/Widgets.entitlements`.
4. Run the **Melodica** scheme on an iPhone or iPad (simulator or device), or on *My Mac*.
   Run **Melodica Watch App** for the Watch.

Then sign in to your server. Plex uses a code at plex.tv/link. For Jellyfin, enter its address and use Quick Connect. For Navidrome, enter its address, user and password.

**Tests**

```bash
cd Packages/PlexKit && swift test
```

## Architecture

```
Melodica/            The app: one multiplatform SwiftUI target (iPhone, iPad, Mac)
├─ App/              App state (AppModel), the open Library, settings, Watch link, widget sync
├─ Player/           PlayerModel, queue, Now Playing and remote commands
├─ Features/         Screens: Onboarding, Home, Library, Search, Now Playing, Settings
├─ Customization/    Themes, Home components, library layouts
├─ Mac/              Mac window, toolbar player, MiniPlayer
└─ Resources/        Icon, assets, String Catalogs (14 languages)
MelodicaWatch/       Apple Watch app: player, library, downloads
MelodicaWidgets/     Widgets and Control Center controls
Shared/              Data shared with the widgets through the App Group
Packages/PlexKit/    Platform-independent package: servers, audio engine, downloads, lyrics
├─ Core/             MusicServer protocol, capabilities, the session sent to the Watch
├─ Clients/          Plex: plex.tv sign-in, discovery, library, transcoding
├─ Jellyfin/         Jellyfin client and MusicServer
├─ Subsonic/         Subsonic/OpenSubsonic client and MusicServer
├─ Audio/, Playback/ AVAudioEngine player, FLAC decoder, loudness, transcoding
└─ Downloads/, Lyrics/ Offline files per server, synced lyrics
Docs/                Design notes (MultiServer.md) and README images
```

The app never talks to a server directly. Everything goes through the **`MusicServer`**
protocol, which asks questions rather than building filter strings: artists, albums, an item's
children, search, playlists, favourites, most played, lyrics, a stream or download URL. Each
server says what it can do with **`ServerCapabilities`** (play history, star ratings, lyrics,
loudness, transcoding, popular tracks), and the UI hides what isn't there. Plex, Jellyfin and
Subsonic items are all mapped to one shared model. [Docs/MultiServer.md](Docs/MultiServer.md)
explains the design.

## Privacy

- Melodica connects **only to your server** (and to plex.tv to sign in to Plex). There's no analytics, no tracking and no account of its own.
- **Passwords are never stored.**
  - Plex sign-in happens on plex.tv.
  - Jellyfin keeps an access token.
  - Subsonic keeps only a salted token made from the password.
- Tokens live in the **Keychain**. The Watch gets only tokens from the iPhone, never a password.

## Localization

All strings are in String Catalogs (`Localizable.xcstrings`, one each for the app, the widgets
and the Watch). Melodica speaks **English**, **Italian**, **Spanish**, **French**, **German**,
**Brazilian Portuguese**, **Dutch**, **Japanese**, **Simplified Chinese**, **Polish**, **Russian**,
**Korean**, **Swedish** and **Turkish**. To add a
language, open the project's **Info ▸ Localizations**, and Xcode lists every string to translate.

## Acknowledgements

- [Plex](https://www.plex.tv), [Jellyfin](https://jellyfin.org) and [Navidrome](https://www.navidrome.org) /
  the [OpenSubsonic](https://opensubsonic.netlify.app) API, for the servers this app talks to.
- Apple's frameworks do the heavy lifting: SwiftUI, AVFoundation, Translation, WidgetKit, App Intents and WatchConnectivity.

> Melodica is an independent project, not affiliated with Plex Inc., Jellyfin or Navidrome.
> Album art in the screenshots belongs to its respective owners.
