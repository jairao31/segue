<img src="docs/images/icon.png" width="96" alt="">

# Segue

A native Mac app for practising DJing. Download music you are allowed to keep, find which tracks mix well, plan a set, and learn your controller.

> **Why this exists:** I built Segue to learn to DJ. The download feature is there only to get tracks to practise with. It is not meant for infringing copyright, for sharing or selling music, or for playing downloaded tracks in public or commercially. Please buy or license the music you perform with and support the artists.

Segue is a personal project. It runs on your Mac only: no account, no server, no analytics. It was called Grab until December 2026.

![The Crate and Mix Finder](docs/images/crate.png)

## What it does

**Downloads**
- Paste a video or playlist link and save it as audio (MP3 or M4A) or video (MP4).
- Download a whole playlist or only the tracks you pick, with pause, cancel and retry.

**Crate and Mix Finder**
- Keep your tracks in one library with BPM and key, shown as a note name and a Camelot code.
- Analyses key and BPM on your Mac.
- Choose a track to see what mixes well after it, and why, on a Camelot wheel.
- Tidy Crate: clean names like `03_Artist_-_Title_[FREE DL]_320kbps`, find songs added twice, and fill in missing genres. It changes what the Crate shows, never your files.

**Learn**
- A clickable guide to the Pioneer DJ DDJ-FLX4.
- Short drills to do on the controller, using two tracks from your Crate.
- A searchable glossary.

**Sets**
- Put tracks in order and see which joins are smooth, bold or risky.
- Suggest an order, then practise any join.
- Export an M3U8 playlist, or a folder of numbered tracks with its playlist.

| Sets | Learn |
| --- | --- |
| ![A planned set](docs/images/sets.png) | ![The deck guide](docs/images/learn.png) |

![Downloads](docs/images/downloads.png)

The screenshots show made-up sample tracks.

## Requirements

- macOS 26 or later
- Xcode 26 or later (for Swift and the icon tools)

## Build and install

```bash
git clone https://github.com/jairao31/segue.git
```

```bash
cd segue
```

```bash
./build.sh --open
```

This builds the app, installs it to `~/Applications/Segue.app` and opens it. There is no Xcode project: it is a Swift package.

On first launch Segue downloads [yt-dlp](https://github.com/yt-dlp/yt-dlp) (The Unlicense) and [FFmpeg](https://ffmpeg.org) (GPL 3 or later, built by [Martin Riedl](https://ffmpeg.martin-riedl.de)). Neither is included in this repository. Data is kept in `~/Library/Application Support/Segue/`.

## Development

| Task | Command |
| --- | --- |
| Unit tests | `swift test --scratch-path ~/Library/Developer/Segue/test-build` |
| Self-test of the installed app, on a temporary database | `tools/selftest.sh` |
| Screenshots of every page, light and dark | `tools/snap.sh` |
| Layout checks | `tools/grid-lint.sh` |

- `Sources/Segue/` is the SwiftUI app.
- `Sources/SegueKit/` holds the rules and data logic, with tests in `Tests/SegueKitTests/`.
- `docs/` has the [brief](docs/BRIEF.md), [user stories](docs/STORIES.md) and [glossary](docs/GLOSSARY.md).

## Known limits

- Key detection is an estimate. On the 27 tracks it was tuned with, it matched rekordbox on 17, so check keys by ear.
- YouTube sometimes asks a connection to sign in, and downloads fail until it stops. Segue does not sign in or use browser cookies.
- The folder export has not yet been confirmed to import cleanly into rekordbox.
- Genre lookup asks MusicBrainz and only finds songs people have tagged there, so unreleased tracks and edits often get no genre. Only artist and title are sent.

## Fair use

Segue is for learning and private practice. That purpose alone does not give permission to download copyrighted music, and you are responsible for what you download. Only download content you are allowed to keep: your own, Creative Commons, public domain, or where the site permits it. Downloading from some sites may breach their terms. Segue does not bypass sign-ins, paywalls or private videos.

Pioneer DJ, DDJ-FLX4 and rekordbox are trademarks of their owners. Segue is not affiliated with or endorsed by them.

## License

[MIT](LICENSE). It covers Segue's own code; yt-dlp and FFmpeg keep their own licenses.
