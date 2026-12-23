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
- Download a whole playlist or only the tracks you pick, with pause, cancel and retry.

**Crate and Mix Finder**
- Keep your tracks in one library with BPM and key, shown as a note name and a Camelot code.
- Analyses key and BPM on your Mac.
- Choose a track to see what mixes well after it, and why, on a Camelot wheel.
- Tidy Crate: clean names like `03_Artist_-_Title_[FREE DL]_320kbps`, find songs added twice, and fill in missing genres. It changes what the Crate shows, never your files.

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
| ![Link preview, browser selector and download queue](docs/images/downloads.png) | ![Track library with BPM, keys and suggested matches](docs/images/crate.png) |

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

1. In **Downloads**, paste a link you have permission to save. Leave **YouTube · Off** selected for public links.
2. If YouTube requests verification, sign in to YouTube in Chrome or Brave on the same Mac. Choose that browser in the **YouTube** menu and read the access prompt. The selection resets when Segue quits.
3. Check the preview, select **Audio**, choose a format and download. Verify playback in the Crate.

The optional browser setting lets yt-dlp read the selected browser profile’s cookies, including cookies for other sites. Segue passes the browser name for YouTube requests and does not export cookies. Use a separate browser profile for testing where possible. To stop using the session, select **Off**.

The development Mac also had Homebrew FFmpeg and a local yt-dlp configuration enabling Node.js. Those machine-specific settings are outside this repository. Check **Settings → Downloader** if setup fails on a fresh Mac.

**Known issue.** On the development Mac, macOS denied access to both browser profiles. A public MP3 downloaded and passed an audio stream check, but a signed-in YouTube Music download remains unverified. If the browser session cannot be read, check the browser is signed in and select it again to retry. A successful sample run does not test YouTube. Local music works independently.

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
- YouTube may still require verification or refuse a download even with a browser session.
- The folder export has not yet been confirmed to import cleanly into rekordbox.
- Genre lookup asks MusicBrainz and only finds songs people have tagged there, so unreleased tracks and edits often get no genre. Only artist and title are sent.

## Fair use

Segue is for learning and private practice. That purpose alone does not give permission to download copyrighted music, and you are responsible for what you download. Only download content you are allowed to keep: your own, Creative Commons, public domain, or where the site permits it. Downloading from some sites may breach their terms. Segue does not bypass sign-ins, paywalls or private videos.

Pioneer DJ, DDJ-FLX4 and rekordbox are trademarks of their owners. Segue is not affiliated with or endorsed by them.

## License

[MIT](LICENSE). It covers Segue's own code; yt-dlp and FFmpeg keep their own licenses.
