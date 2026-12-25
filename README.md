<div align="center">

<img src="Docs/Images/icon.png" width="128" height="128" alt="Orfea app icon">

# Orfea

**Your music, from your own server, on all your Apple devices.**

A native music player for **Plex**, **Jellyfin** and **Navidrome** (or any Subsonic server),
made in the spirit of Apple Music for iPhone, iPad, Mac and Apple Watch.

![Platforms](https://img.shields.io/badge/platforms-iOS%20·%20iPadOS%20·%20macOS%20·%20watchOS%2026-black)
![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI%20·%20Liquid%20Glass-0A84FF)
![Languages](https://img.shields.io/badge/languages-14-lightgrey)
![Servers](https://img.shields.io/badge/servers-Plex%20·%20Jellyfin%20·%20Navidrome-E5A00D)

</div>

<p align="center">
  <img src="Docs/Images/iphone-home.jpg" width="19%" alt="Home on iPhone">
  <img src="Docs/Images/iphone-album.jpg" width="19%" alt="An album page tinted by its cover">
  <img src="Docs/Images/iphone-player.jpg" width="19%" alt="Now Playing">
  <img src="Docs/Images/iphone-artist.jpg" width="19%" alt="An artist page">
  <img src="Docs/Images/iphone-studio.jpg" width="19%" alt="A wallpaper made from an album">
</p>

<p align="center"><sub>Every screenshot shows Orfea as it comes: the <b>Classic</b> theme, the <b>Orfea</b> red accent, light mode, in English, on a real Plex library.</sub></p>

---

## Why Orfea

You've ripped, tagged and organised your music for years. Orfea is the player it deserves:
it feels like it was made by Apple, and it treats your files with respect.

- 🎧 **Lossless, really.** Its own audio engine plays FLAC up to 24-bit/192 kHz as it is, gapless, and shows you every step of the signal path.
- 🎯 **The right file for where you listen.** Over Bluetooth, a 192 kHz file can come lossless at 48 kHz: about 70% less data, and still lossless until Bluetooth's own compression.
- 🎨 **Beautiful by default.** Every album and artist page takes its colours from the artwork, with zoom transitions and Liquid Glass throughout.
- 🗂️ **Three servers, one app.** Sign in to Plex, Jellyfin and Navidrome, and switch between them with a tap.
- 📱 **On every screen.** iPhone, iPad, Mac and Apple Watch, plus widgets, Control Center and Siri.
- 🖼️ **Make something of it.** Turn any song or album into a wallpaper drawn from its sound.
- 🔒 **Yours alone.** Orfea talks only to your server (and plex.tv to sign in to Plex): no account of its own, no analytics, no tracking.

## On every screen

<p align="center">
  <img src="Docs/Images/mac-album.png" width="80%" alt="Orfea on the Mac: an album page with the floating player">
</p>
<p align="center">
  <img src="Docs/Images/mac-player.png" width="49%" alt="Now Playing on the Mac with Up Next">
  <img src="Docs/Images/ipad-home.jpg" width="49%" alt="Home on iPad: the sidebar beside the page and the floating player">
</p>
<p align="center">
  <img src="Docs/Images/ipad-album.jpg" width="49%" alt="An album page on iPad, its colour washing down from the top">
  <img src="Docs/Images/ipad-player.jpg" width="49%" alt="Now Playing on iPad with Up Next beside the cover">
</p>
<p align="center">
  <img src="Docs/Images/watch-home.png" width="22%" alt="Orfea on Apple Watch">
  &nbsp;&nbsp;
  <img src="Docs/Images/watch-player.png" width="22%" alt="The Watch as a remote for the iPhone">
</p>

## Features

### 🗄️ Servers

| | Plex | Jellyfin | Navidrome / Subsonic |
|---|:---:|:---:|:---:|
| Sign-in | at plex.tv, no password in the app | Quick Connect or password | Password (only a salted token is kept) |
| Browse and search | ✅ | ✅ | ✅ |
| Playlists, made and edited in the app | ✅ | ✅ | ✅ |
| Lossless streaming (FLAC, ALAC, WAV, AIFF) | ✅ | ✅ | ✅ |
| Lossless at the output's own rate | ✅ | ✅ | ✅ needs OpenSubsonic's `transcoding`, as in Navidrome 0.64 |
| Lower qualities (transcoding) | ✅ | ✅ | ✅ |
| Downloads for offline | ✅ | ✅ | ✅ |
| Favourites | ✅ | ✅ | ✅ |
| Star ratings | ✅ | — | ✅ |
| Synced lyrics | ✅ | ✅ | ✅ |
| Volume normalization | ✅ loudness analysis | ✅ the server's, or measured on the device | ✅ ReplayGain, or measured on the device |
| Artist biographies | ✅ | ✅ if the server has them | ✅ if the server gets them (Last.fm) |
| Singles, EPs and live albums apart | ✅ | — | ✅ if the server tells |
| Waveform seek bar | ✅ loudness analysis | ✅ worked out on the device | ✅ worked out on the device |
| Listening history and stats | ✅ | ✅ kept on the device | ✅ kept on the device |
| Plays reported to the server | ✅ | ✅ | ✅ scrobbles |
| Apple Watch | ✅ | ✅ | ✅ |

Orfea remembers every server you've signed in to: **Settings ▸ Change Server** switches
between them without signing in again. Downloads, the play queue and the widgets are kept
apart for each server.

### ▶️ Playback

- **Its own audio engine**, built on `AVAudioEngine`, with a native FLAC reader and decoder that streams over HTTP ranges. ALAC, WAV, AIFF, MP3, AAC and Opus play as they are too, decoded by the system. What it can't read (WavPack, WMA, surround files…) the server converts: to FLAC if the file is lossless, or else to MP3.
- **Gapless playback** and **crossfade**, with exact seeking in streams and downloaded files alike.
- **Volume normalization** from the server's loudness data (Plex or Jellyfin analysis, ReplayGain). Where there's none, Orfea measures the songs itself (ITU-R BS.1770) over Wi-Fi while others play, and remembers it. The songs of an album played together all get the same gain, so it keeps its balance.
- **Equalizer**: ten bands to drag over the music's live spectrum, twenty profiles to start from and your own to save. It's a tap away in the player and in the player bar (or hidden, from Settings), it lowers the level by just what a boost needs so nothing clips, and off it leaves every sample alone.
- **Devices**: Orfea remembers whatever you listen on, headphones, speakers, screens and the device itself, each with its own equalizer profile, name and icon. Change output and the sound follows: silently, with a brief notice, or asking first. The same headphones over Bluetooth and on the cable can be combined into one.
- **Adapt to Audio Output** (off by default): with Original quality, the server sends FLAC at the highest rate the output can use, 48 kHz over Bluetooth, AirPlay, HDMI, in the car or on the iPhone's own speakers. A cable or a USB device gets what it turns out to support, the Mac what its output is set to. The player then says **Optimized**, and the Signal Path why. Files at 48 kHz or less, and downloads, play as they are.
- **Signal Path** shows the source format, how it reaches you (original, optimized, transcoded or downloaded), what was done to it and where it plays.
- Knows your **output device** and shows its own symbol: AirPods, AirPods Max (also over USB-C), HomePod and more.
- **Streaming quality** set apart for Wi-Fi and cellular: Original, 320, 192 or 128 kbps.
- Now Playing on the Lock Screen and in the Dynamic Island, AirPlay, and remote commands from headphones and the Watch.

<p align="center">
  <img src="Docs/Images/iphone-signal.jpg" width="24%" alt="The Signal Path sheet">
</p>

### 🎤 Now Playing

- A player with Apple Music's proportions that **zooms out of the mini player**. Pull it down by the cover to close it.
- **Landscape on iPhone**, if you want it: only the player turns, the rest of the app stays upright.
- **Synced lyrics** that follow the song and scroll on their own, with **on-device translation** through Apple's Translation framework. Lyrics are saved once loaded, so they're there next time even offline. Artist bios can be translated too.
- A **waveform seek bar** drawn from the track's real loudness, on iPhone and iPad, and live **visualizers**. Where the server has no analysis, Orfea listens to the song once over Wi-Fi, in a few seconds, and remembers it.
- **Up Next** with drag to reorder, shuffle and repeat. Tap the title or the artist to go to the album or the artist.

### 🏠 Home and library

- **Home is made of components** you arrange yourself, 13 kinds in all:
  - continue listening, recently played and recently added;
  - most played (by week, month, year or all time), favourite songs, top artists;
  - album of the day, on this day, genre of the day, decade of the day;
  - rediscover, never played and playlists.
- Each component has **its own style**: carousel, Cover Flow, grid, mosaic, list, vinyl, hero or spotlight.
- **Album and artist pages coloured by their artwork.** Artist pages have a hero photo, Top Songs and the whole discography, with singles, EPs and live albums in sections of their own.
- **The iPhone's Library page, three ways:** tiles, tabs, or a wall of your covers.
- **Playlists** you make, rename, reorder and delete in the app.
- **Search** as you type, everything at once or only artists, albums, songs or playlists, with your recent searches kept apart for each server.
- Library lists **your way**:
  - list, grid or an artwork wall, in three densities;
  - sorted by name, artist, album, year, recently added, recently played, most played or at random;
  - filtered by favourites, played or never played;
  - a letter index, as in Music.
- **Opens at once**: it remembers the last connection, keeps covers on disk and has Home ready before the network answers.

<p align="center">
  <img src="Docs/Images/iphone-albums.jpg" width="24%" alt="Albums as a grid">
</p>

### 🖼️ Wallpaper Studio

Choose **Create Wallpaper…** from the menu of any song or album, and Orfea listens to it and
draws a picture from what it hears.

- **Nine styles:** Spectrum, Ridges, Grooves, Bars, Waves, Aura, Dots, Poster and Verse (a line of the lyrics).
- **Four palettes:** from the cover, Night, Paper, and Black & White.
- **Five formats:** iPhone, iPad, Mac, ultrawide and square.
- A dice button for a new variation, then save it to Photos or share it.
- It listens to a small, fast stream instead of the full lossless file, so an album takes seconds.

### 🎨 Personalization

**Settings ▸ Personalization** changes almost everything, with a live preview of each change:

- **Themes** for the player, one tap each: Classic, UltraBlur, Vinyl, Club, Night and Editorial.
- **Or your own mix:** background (Gradient, UltraBlur, Aurora, Solid, Black), cover (rounded, square, circle, spinning vinyl), seek bar (bar, waveform, line), visualizer, controls and type.
- **Lyrics size**, the favourites star, the **accent colour**, the **Home** components, the **library** layouts and the **iPhone tab bar**.

<p align="center">
  <img src="Docs/Images/iphone-themes.jpg" width="24%" alt="Themes and Style">
</p>

### ⬇️ Downloads and offline

- Download albums, playlists or single songs at **their own quality**: Original, or a smaller transcode to save space.
- See when a download starts, how far it is and whether it failed.
- Downloads over cellular only if you allow it.
- An **offline mode** plays only what's on the device when there's no connection.

### ⌚ Apple Watch

- **Follows the iPhone's server** (Plex, Jellyfin or Navidrome), with no sign-in on the Watch.
- **Plays on its own**, streaming over Wi-Fi or cellular or from **downloads**, with no iPhone nearby. Send albums to it from the iPhone.
- **Or acts as a remote** for what the iPhone is playing.
- Home, albums, artists, playlists and **search**. A **Digital Crown letter mode** jumps through long lists.
- **Complications** for every watch face and a **Smart Stack** widget.
- Opens at once from its own cache of lists and artwork.

### 🧩 Widgets, controls and Siri

- **Home Screen and Lock Screen widgets:** Now Playing, Album of the Day, Recently Played, Top This Month and Shuffle Favorites. Tap an album to open it in the app.
- **Control Center controls:** Play/Pause and Shuffle Favorites.
- **"Hey Siri, play Off the Wall by Michael Jackson on Orfea."** Siri finds it on your server and plays it, your way: the album or the song when a name is both (or ask each time), the studio recording before a live one or a remix, the original album before a greatest hits, and an artist's top songs or all of them shuffled.
- **App Intents** for Shortcuts: play, pause, next, previous and shuffle favourites.

### 📱 iPad

The Mac's window, made for touch:

- A **sidebar** with search, the library, recently played and playlists, beside the page. On an iPad mini held upright it slides over the page from a button, as in Music.
- The cover's colour **washes down from the top** of every album, artist and playlist page, straight across the sidebar.
- A **floating player** at the bottom, with lyrics and Up Next in a glass card beside the page.
- A full-screen **Now Playing** with lyrics or Up Next next to the cover; pull it down to close it.
- An artists browser, genres and a songs table, as on the Mac.
- In Split View or Slide Over, when the window gets narrow, the iPhone's tabs.

### 💻 Mac

A real Mac app, not a stretched iPad:

- A window like Music's: a **sidebar** with the library, recently played and pinned playlists, and a search field.
- A **floating player** at the bottom, with lyrics and Up Next in a glass card beside the page.
- A full-window **Now Playing** with lyrics or Up Next next to the cover.
- A **MiniPlayer** window and a **menu bar player**.
- A songs table with Year and Plays columns, an artists browser and genres.
- **Settings** in tabs, **Personalization** in its own window, and menus and keyboard shortcuts for everything.

## Languages

Orfea speaks **14 languages**, in the app, the widgets and the Watch:

| | | |
|---|---|---|
| 🇬🇧 English | 🇮🇹 Italiano | 🇪🇸 Español |
| 🇫🇷 Français | 🇩🇪 Deutsch | 🇧🇷 Português (Brasil) |
| 🇳🇱 Nederlands | 🇵🇱 Polski | 🇸🇪 Svenska |
| 🇹🇷 Türkçe | 🇷🇺 Русский | 🇯🇵 日本語 |
| 🇰🇷 한국어 | 🇨🇳 简体中文 | |

Every string lives in String Catalogs (`Localizable.xcstrings`, one each for the app, the
widgets and the Watch). To add a language, open the project's **Info ▸ Localizations**:
Xcode then lists every string left to translate.

## Roadmap

**Done**
- [x] Plex: sign-in, server discovery, browsing, search, playlists
- [x] Own audio engine: gapless, exact seeking, crossfade, normalization, equalizer with a profile per device, signal path
- [x] Apple Music–style design: artwork-tinted pages, zoom transitions, a new player
- [x] Synced lyrics with on-device translation, kept for offline
- [x] Downloads, offline mode, streaming quality per network
- [x] Every common format streamed as it is, lossless or not
- [x] Lossless streaming fitted to the audio output, on every server
- [x] Playlists made and edited in the app
- [x] iPhone player in landscape, and a Library page in three layouts
- [x] Waveform seek bar and volume normalization on every server
- [x] Search with filters and recent searches, on every server
- [x] Personalization: themes, player looks, a Home made of components, library layouts
- [x] Widgets, Control Center controls, App Intents, playing by name with Siri
- [x] **Multi-server:** Jellyfin and Navidrome/Subsonic, an onboarding that lets you choose, quick switching, data kept apart per server
- [x] Listening history for Jellyfin and Navidrome, kept on the device
- [x] Apple Watch: streaming, downloads, search, complications, and a remote for the iPhone
- [x] A Mac app redesigned from scratch
- [x] An iPad app built on the Mac's window, for touch
- [x] Wallpaper Studio
- [x] Fourteen languages

**Next**
- [ ] 🧪 A public TestFlight beta
- [ ] 🚗 CarPlay
- [ ] 🧱 Split `PlexKit` into modules: a shared core plus Plex, Jellyfin and Subsonic

**Not planned for now:** radio and "sonic" mixes, scrobbling to Last.fm from the app (Navidrome can do it itself), one library across several servers.

## Getting started

**Requirements:** Xcode 26 or later; iOS, iPadOS, macOS and watchOS 26 or later.

1. Clone the repository and open `Orfea.xcodeproj`.
2. In **Signing & Capabilities**, pick your Team for the **Orfea**, **OrfeaWidgets**, **Orfea Watch App** and **OrfeaWatchWidgets** targets.
   A free Personal Team works, but apps then expire after 7 days on a device.
3. If the bundle ID `dev.orfea.Orfea` or the App Group `group.dev.orfea.Orfea` is taken, change them to your own.
   Use the same App Group in `Config/Orfea-iOS.entitlements` and `Config/Widgets.entitlements`.
4. Run the **Orfea** scheme on an iPhone or iPad (simulator or device), or on *My Mac*.
   Run **Orfea Watch App** for the Watch: Xcode needs the matching watchOS platform installed.

Then sign in to your server. Plex opens plex.tv to approve the app. For Jellyfin, enter its
address and use Quick Connect. For Navidrome, enter its address, user and password.

**Tests**

```bash
cd Packages/PlexKit && swift test
```

## Architecture

```
Orfea/               The app: one multiplatform SwiftUI target (iPhone, iPad, Mac)
├─ App/              App state (AppModel), the open Library, settings, Watch link, widget sync
├─ Player/           PlayerModel, queue, Now Playing and remote commands
├─ Features/         Screens: Onboarding, Home, Library, Search, Now Playing, Studio, Settings
├─ Customization/    Themes, Home components, library layouts
├─ Mac/              Mac window, sidebar, floating player, Now Playing, MiniPlayer, menu bar player
└─ Resources/        Assets and String Catalogs (14 languages)
OrfeaWatch/          Apple Watch app: player, remote, library, search, downloads
OrfeaWidgets/        Widgets and Control Center controls
OrfeaWatchWidgets/   Watch complications and Smart Stack widget
Shared/              Data shared with the widgets through the App Group
WatchShared/         Data shared with the Watch complications
Packages/PlexKit/    Platform-independent package: servers, audio engine, downloads, lyrics
├─ Core/             MusicServer protocol, capabilities, the session sent to the Watch
├─ Clients/          Plex: plex.tv sign-in, discovery, library, transcoding
├─ Jellyfin/         Jellyfin client and MusicServer
├─ Subsonic/         Subsonic/OpenSubsonic client and MusicServer
├─ Audio/, Playback/ AVAudioEngine player, FLAC decoder, loudness, transcoding
└─ Downloads/, Lyrics/ Offline files per server, synced lyrics kept on disk
OrfeaDemo/, scripts/ UI tests that record the demo clips from the simulator
Docs/                Design notes (MultiServer.md) and README images
```

The app never talks to a server directly. Everything goes through the **`MusicServer`**
protocol, which asks questions rather than building filter strings: artists, albums, an item's
children, search, playlists, favourites, most played, lyrics, a stream or download URL. Each
server says what it can do through **`ServerCapabilities`** (play history, star ratings, lyrics,
loudness, transcoding, popular tracks), and the interface hides what isn't there. Plex, Jellyfin
and Subsonic items all map to one shared model. [Docs/MultiServer.md](Docs/MultiServer.md)
explains the design.

## Privacy

- Orfea connects **only to your server**, and to plex.tv to sign in to Plex. There's no analytics, no tracking and no account of its own.
- **Passwords are never stored.**
  - Plex sign-in happens on plex.tv.
  - Jellyfin keeps an access token.
  - Subsonic keeps only a salted token made from the password.
- Tokens live in the **Keychain**. The Watch gets tokens from the iPhone, never a password.

## Acknowledgements

- [Plex](https://www.plex.tv), [Jellyfin](https://jellyfin.org) and [Navidrome](https://www.navidrome.org) /
  the [OpenSubsonic](https://opensubsonic.netlify.app) API, for the servers this app talks to.
- Apple's frameworks do the heavy lifting: SwiftUI, AVFoundation, Accelerate, Translation, WidgetKit, App Intents and WatchConnectivity.

> Orfea is an independent project, not affiliated with Apple, Plex Inc., Jellyfin or Navidrome.
> Album art and artist photos in the screenshots belong to their respective owners.
