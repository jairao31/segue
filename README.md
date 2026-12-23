<img src="docs/images/icon.png" width="96" alt="">

# Segue

A native Mac app for practising DJing. Download music you are allowed to keep, find which tracks mix well, plan a set, and learn your controller.

> **Why this exists:** I built Segue to learn to DJ. The download feature is there only to get tracks to practise with. It is not meant for infringing copyright, for sharing or selling music, or for playing downloaded tracks in public or commercially. Please buy or license the music you perform with and support the artists.

Segue is a personal project. It runs on your Mac only: no account, no server, no analytics. It was called Grab until December 2026.

![Segue Studio with a practice shortcut, library counts and recently added tracks](docs/images/studio.png)

## Practice Studio

Start with the [practice walkthrough](docs/STUDIO.md) or [try the branch on another Mac](#try-the-branch-on-another-mac).

The Studio dashboard links the Crate, Practice, Sets and Review. Preview audio with waveform seeking, tempo-based loops and cues. Edit tags, energy and ratings, protect corrected values, find exact copies and relink moved files. Practise a suggested transition, log attempts, review a recording or build an approximate timed set and export its transition notes. Downloads can group multiple individual links into one collection.

| Practice | Review |
| --- | --- |
| ![Transition coach with a track pair, drill timer and waveform](docs/images/practice.png) | ![Recording review with a waveform and timestamped notes](docs/images/review.png) |

## What it does

**Downloads**
- Paste a video or playlist link and save it as audio (MP3 or M4A) or video (MP4).
- Download a whole playlist or only the tracks you pick, with pause, cancel and retry. Quit halfway and resume it later.
- Paste a link to a DJ set that lists its songs, check the match Segue found for each one, and download the ones you pick.

**Crate and Mix Finder**
- Keep your tracks in one library with BPM and key, shown as a note name and a Camelot code.
- Analyses key, BPM and energy (1 to 10) on your Mac, and marks keys to check by ear.
- Edit genre, tags, energy and rating for several tracks at once.
- Choose a track to see what mixes well after it, and why, on a Camelot wheel.
- Tidy Crate: clean names like `03_Artist_-_Title_[FREE DL]_320kbps`, find songs added twice, and fill in missing genres. It changes what the Crate shows, never your files.

**Practice**
- Waveforms show every 8 bars, where the music changes, and a good place to start the next track.
- Rate each mix. Hard pairs come back the next day, and good ones wait longer. A chart shows your weeks.

**Learn**
- A clickable guide to the Pioneer DJ DDJ-FLX4.
- Short drills to do on the controller, using two tracks from your Crate.
- A searchable glossary. Switching tabs keeps your selected control, drill and glossary search. Use ⌥⌘1, ⌥⌘2 and ⌥⌘3 to switch, and ⇧⌘Return to toggle drill completion.

**Sets**
- Put tracks in order and see which joins are smooth, bold or risky.
- Suggest an order, then practise any join.
- Export an M3U8 playlist, or a folder of numbered tracks with its playlist.

## Explore the app

| Downloads | Crate and Mix Finder |
| --- | --- |
| ![Link preview and download queue](docs/images/downloads.png) | ![Track library with BPM, keys and suggested matches](docs/images/crate.png) |

| Sets | Learn |
| --- | --- |
| ![Set order with energy curve and transition suggestions](docs/images/sets.png) | ![Interactive DDJ-FLX4 controller guide](docs/images/learn.png) |

Captured in dark mode with sample tracks and simulated downloads. Select any screenshot to view it at full size.

## Requirements

- macOS 26 or later
- Xcode 26 or later (for Swift and the icon tools)

## Try the branch on another Mac

Open Xcode once to finish installing its components. In Terminal, clone the feature branch into a separate folder.

```bash
git clone --branch local/practice-studio https://github.com/jairao31/segue.git segue-studio
cd segue-studio
./tools/review.sh --check
./tools/review.sh
```

The first run should print `STUDIO PASS`. The second opens a fresh temporary library with generated audio and simulated downloads. Try playing a track, seeking in the waveform, logging a transition and switching between Deck, Drills and Glossary. Quit the sample app before installing.

## Build and install

To test your own files or real downloads, run the following from the checkout. This replaces the copy in your personal Applications folder. If you already use Segue, quit it and back up `~/Library/Application Support/Segue/` first.

```bash
./build.sh --open
```

The Swift package installs to `~/Applications/Segue.app`. Libraries, practice history and music stay on each Mac. Cloning the repository does not transfer them. Use **Add Music** to import local files.

On first launch Segue downloads [yt-dlp](https://github.com/yt-dlp/yt-dlp) (The Unlicense) and [FFmpeg](https://ffmpeg.org) (GPL 3 or later, built by [Martin Riedl](https://ffmpeg.martin-riedl.de)). Neither is included in this repository. Data is kept in `~/Library/Application Support/Segue/`.

## YouTube Music

1. In **Downloads**, paste a link you have permission to save.
2. Check the preview, select **Audio**, choose a format and download. Verify playback in the Crate.

The development Mac also had Homebrew FFmpeg and a local yt-dlp configuration enabling Node.js. Those machine-specific settings are outside this repository. Check **Settings → Downloader** if setup fails on a fresh Mac.

Segue does not sign in to YouTube. Some networks make YouTube ask for a sign-in, so a download that fails on one may work on another.

## Development

| Task | Command |
| --- | --- |
| Unit tests | `swift test -c release -Xswiftc -enable-testing --scratch-path ~/Library/Developer/Segue/test-release` |
| Self-test of the installed app, on a temporary database | `tools/selftest.sh` |
| Screenshots of every page, light and dark | `tools/snap.sh` |
| Layout checks | `tools/grid-lint.sh` |

- `Sources/Segue/` is the SwiftUI app.
- `Sources/SegueKit/` holds the rules and data logic, with tests in `Tests/SegueKitTests/`.
- `docs/` has the [brief](docs/BRIEF.md), [user stories](docs/STORIES.md) and [glossary](docs/GLOSSARY.md).

## Known limits

- Key detection is an estimate. On the 25 tracks it was tuned with, it matched rekordbox on 22, and other music may do worse. Keys marked with "?" need a check by ear.
- Energy has no agreed scale. Use it to sort your own tracks.
- Phrase lines assume 4/4 music with a steady tempo.
- A DJ set can only be split when its page lists the songs. Segue does not recognise songs by sound.
- YouTube may ask for a sign-in or refuse a download, more often on some networks.
- The folder export has not yet been confirmed to import cleanly into rekordbox.
- Genre lookup asks MusicBrainz and only finds songs people have tagged there, so unreleased tracks and edits often get no genre. Only artist and title are sent.

## Fair use

Segue is for learning and private practice. That purpose alone does not give permission to download copyrighted music, and you are responsible for what you download. Only download content you are allowed to keep: your own, Creative Commons, public domain, or where the site permits it. Downloading from some sites may breach their terms. Segue does not bypass sign-ins, paywalls or private videos.

Pioneer DJ, DDJ-FLX4 and rekordbox are trademarks of their owners. Segue is not affiliated with or endorsed by them.

## License

[MIT](LICENSE). It covers Segue's own code; yt-dlp and FFmpeg keep their own licenses.
