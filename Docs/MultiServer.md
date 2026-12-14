# Melodica multi-server: Plex + Jellyfin + Navidrome (Subsonic)

Branch: `multi-server`. Experimental: `main` stays Plex-only until this is solid.

## Where we are

The app is less tied to Plex than it looks:

- All network calls go through a single client, `PlexServerClient`, with about 28 methods used by the app. The busiest are `metadata`, `children`, `albums`, `playlists`, `search`, `audioSource` and `imageURL`.
- The data model `PlexMetadata` is already generic. It holds an id, the parent (album) and grandparent (artist), opaque artwork paths, duration, play count, rating, genres and file info. A Jellyfin or Subsonic item fits it well.
- The audio engine (`AudioEnginePlayer`, FLAC decoder, buffering, spectrum, loudness) is independent of Plex. It just needs a byte stream.

Truly Plex-only:

1. **Login**: plex.tv PIN, server discovery, connection choice (`AppModel`, `PlexTVClient`, `PlexConnectionResolver`).
2. **Home**: Plex's filter syntax (`viewCount>>`, `filterValues("genre")`, `sort=random`) and the play history (`plays(since:)`) for "most played this month" and listening statistics.
3. **Streaming**: Plex transcoding (HLS, start/stop of the transcode session) and `reportTimeline`.
4. **Loudness/lyrics**: Plex endpoints.

## Architecture

Split the `PlexKit` package into modules:

| Module | Contents |
|---|---|
| `MelodicaCore` | Common model (today's `PlexMetadata`, later renamed `MediaItem`), the `MusicServer` protocol, `ServerCapabilities`, audio engine, downloads, lyrics, Keychain |
| `PlexKit` | Plex implementation (current code) |
| `SubsonicKit` | Navidrome and any OpenSubsonic server |
| `JellyfinKit` | Jellyfin |

`MusicServer` protocol, shaped by what the app actually uses. These are semantic questions, not filter strings:

```swift
protocol MusicServer: Sendable {
    var capabilities: ServerCapabilities { get }
    func artists(sort:limit:) / albums(_ query: AlbumQuery) / item(id) / children(of:) / allTracks(of:)
    func search(_:limit:) / playlists() / playlistItems(_:)
    func favorites(limit:) / setFavorite / rate(_:stars:)
    func genres() / decades()
    func mostPlayed(_ content, period) / recentlyPlayed / recentlyAdded / random / neverPlayed
    func artistTopTracks(_:limit:)
    func imageURL(for:size:)
    func audioSource(for:quality:localFile:)
    func reportPlayback(_ event)          // play / pause / progress / end
    func lyrics(for:) / loudness(for:)     // optional: capabilities say whether they exist
}
```

`AlbumQuery` is a small enum: `.recentlyAdded`, `.recentlyPlayed`, `.random`, `.neverPlayed`, `.genre(String)`, `.decade(Int)`, `.alphabetical(start:limit:)`, `.mostPlayed`. Each backend translates it into its own API. `HomeFeed` stops building Plex queries by hand.

`ServerCapabilities` covers play history by period, star ratings, sonically similar, lyrics, loudness, transcoding, playlist editing, and so on. Where something is missing the UI hides it or degrades gracefully. For example, "Most played of the month" becomes "Most played" (all-time count).

## API mapping

| Need | Plex | Subsonic / Navidrome | Jellyfin |
|---|---|---|---|
| Login | plex.tv PIN | URL + user + password → token `md5(password+salt)` (password never sent in clear) | URL + Quick Connect (6-digit code, no password) or user/password → AccessToken |
| Artists | `/library/sections/x/all?type=8` | `getArtists` | `/Artists/AlbumArtists` |
| Albums / tracks | `children` | `getArtist`, `getAlbum` | `/Items?ParentId=…` |
| Recent / new / random | filters | `getAlbumList2?type=recent/newest/random` | `/Items?SortBy=DatePlayed/DateCreated/Random` |
| Most played | history by period | `getAlbumList2?type=frequent` (all time only) | `SortBy=PlayCount` (all time only) |
| Favourites | rating | `star`/`unstar`, `getStarred2` | `IsFavorite`, `/FavoriteItems` |
| Stars 1-5 | `userRating` | `setRating` | ✗ (favourite only) |
| Genres / decades | `filterValues` | `getGenres`, `byYear` | `/MusicGenres`, `Years` |
| Search | `/hubs/search` | `search3` | `/Items?SearchTerm=` |
| Playlists | `/playlists` | `getPlaylists`, `getPlaylist` | `/Playlists`, `/Items?ParentId=` |
| Artwork | `/photo/:/transcode` | `getCoverArt?size=` | `/Items/{id}/Images/Primary?maxHeight=` |
| Stream (original) | direct file | `stream?format=raw` (or `download`) | `/Audio/{id}/stream?static=true` |
| Stream (transcoded) | HLS | `stream?format=mp3|opus&maxBitRate=` (progressive) | `/Audio/{id}/universal?audioCodec=…` |
| Played report | `/:/timeline` | `scrobble` (server play count) | `/Sessions/Playing`, `/Progress`, `/Stopped` |
| Lyrics | Plex | OpenSubsonic `getLyricsBySongId` (Navidrome) | `/Audio/{id}/Lyrics` |
| Loudness / ReplayGain | Plex loudness | OpenSubsonic `replayGain` | `NormalizationGain` |
| Top tracks for an artist | `popularTracks` | `getTopSongs` (needs Last.fm on the server) | ✗ → most played tracks of the artist |

Note: Subsonic "scrobble" updates Navidrome's play count. That is needed for "recently played". It only forwards to Last.fm if *you* enable that in Navidrome.

## Phases (one commit each, everything checked as usual)

0. ✅ **Refactor with no change in behaviour.** `MusicServer` + `ServerCapabilities` (`Core/MusicServer.swift`) and `PlexMusicServer` (client + section). `Library`, `HomeFeed`, player, downloads and widgets go through the protocol. Splitting into modules is left for when the second backend arrives; the Watch stays on Plex for now.
1. ✅ **Navidrome / Subsonic.** Login, browse, artwork, original and transcoded playback, favourites, scrobble. Done: `Subsonic/` (salted-token client, OpenSubsonic models, `SubsonicMusicServer`), sign-in sheet (address, name, password; only the token is kept), "now playing" and scrobble after half the song or 4 minutes, stars 1–5 with 5 = starred, ReplayGain, synced lyrics (`getLyricsBySongId`), transcoding with `timeOffset`. Checked on Navidrome 0.64.2: sign-in, Home with covers, genre/decade shelves, album page, lossless playback, favourite star. Genres offered only with 4+ albums.
2. 🚧 **Jellyfin.** Same, with Quick Connect. Done: `Jellyfin/` (client, `BaseItemDto` → `PlexMetadata`, `JellyfinMusicServer`), sign-in sheet (address → Quick Connect, or name and password → library) from the welcome screen and Settings, session in the Keychain, reopened at launch. No play history: "most played" counts all time, "On this day" hidden. Checked on a real Jellyfin 12.2 server: Quick Connect, Home, artists and albums, Hi-Res FLAC playback, plays reported back. Still to check: search, lyrics, favourites, downloads, Mac.
3. ✅ **Onboarding.** Welcome screen "Where's your music?" with Plex / Jellyfin / Navidrome cards. Settings → Server → Change Server lists the three with the account signed in on each and a tick on the open one: sign-ins are kept, so switching needs no new sign-in; "Sign Out of …" per server, and Sign Out in Settings leaves all of them.
4. ✅ **The rest.** Downloads keyed by server (`server~ratingKey`, old index migrated) and listed for the open server only (all of them offline). One saved queue per server, kept across switches. Widgets: snapshot tied to its server and reset on a switch, covers for any id, "Most Played" instead of "Top This Month" without play history. Watch on `any MusicServer`: the iPhone sends the open server (Plex token or a `RemoteServerSession` with Jellyfin/Subsonic tokens), streams via `MusicServer.streamURL`. CarPlay/Siri go through the same player.

Later, not now: several servers active together and a unified library.

## Testing

For tests I never type your passwords. On each server, create a dedicated test user (e.g. `melodica-test`) with read access to the music library. Or log in yourself in the simulator when I need it.
