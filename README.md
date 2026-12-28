# Grabber

A Mac app that saves YouTube videos at their highest resolution, with subtitles, ready for Kodi.

- **Highest resolution, original quality.** Video and audio are copied, never re-encoded. If YouTube hides some qualities, Grabber stops and tells you instead of saving a lesser copy.
- **Subtitles.** Every uploaded track in every language, plus YouTube's automatic captions in the spoken language, as named tracks inside the MKV. Machine translations are left out.
- **Playlists and channels.** Pick what you want from the list. Videos you already have are marked.
- **Kodi library.** Titles, descriptions, dates, thumbnails and channel artwork are written next to each video.
- **Network drives.** Videos are built on the Mac, then copied across. If the drive is offline, the finished video waits and is moved when it comes back.

## Install

Needs macOS 15 or later on Apple silicon or Intel, and [Homebrew](https://brew.sh).

```bash
brew install yt-dlp ffmpeg deno
```

```bash
./scripts/build-app.sh
```

This creates `build/Grabber.app`; drag it to Applications. Xcode isn't required, only Apple's Command Line Tools.

YouTube changes often. When downloads start failing, use **Update yt-dlp** in the app.

## Set up Kodi

1. In Grabber, choose the folder Kodi reads.
2. In Kodi, add that folder under Videos, set its content to **TV shows**, and choose **Local information only** as the information provider.
3. Update the library after new downloads.

Each channel is a show, each year a season, and episodes are numbered by upload date (`S2024E060101` is the first video from 1 June 2024). To file videos as movies instead, change **Organise as** in Settings and set Kodi's content type to **Movies**.

## Films

With **Organise as** set to **Movies**, Grabber can look films up on [TMDB](https://www.themoviedb.org), which helps when YouTube's title is promotional or in another language.

1. Create a free TMDB account and copy your **API Read Access Token** from [TMDB's API settings](https://www.themoviedb.org/settings/api).
2. Paste it under **Film details** in Grabber's Settings. It is stored in your Keychain.
3. When you add a film, confirm the match while it downloads. If TMDB doesn't list it, type the name and year yourself.

The film is saved as `Name (Year)` with its description, cast, poster and backdrop. Its TMDB number goes in the `.nfo` file so Kodi and tools such as tinyMediaManager can identify it. Films from a playlist wait under **Identify Film…** until you've confirmed each one.

This product uses the TMDB API but is not endorsed or certified by TMDB.

## TV series

1. Paste a playlist link, or paste a channel link and choose **Browse Playlists…**.
2. Switch the list to **TV Series**. Episode and season numbers are read from the titles, in English or Persian; correct any that are wrong.
3. Choose the show on TMDB, or leave it as "Not on TMDB" and type a name.

Episodes are saved as `The Heart/Season 01/The Heart - S01E01.mkv`. When the library holds movies, series go in a separate **TV Shows** folder inside it, or one you choose in Settings. Add that folder to Kodi as its own source with the content set to **TV shows**.

## Members-only and age-restricted videos

Choose the browser you're signed in with in Settings. Its cookies are used only after YouTube refuses an anonymous request. Heavy downloading while signed in can lead YouTube to restrict the account.

## Development

```bash
./scripts/test.sh
```

A real download, to a folder of your choice:

```bash
GRABBER_LIVE=jNQXAC9IVRw GRABBER_OUT=/tmp/grabber-test ./scripts/test.sh --filter LiveTests
```

Only download videos you have the right to save. YouTube's terms restrict downloading.
