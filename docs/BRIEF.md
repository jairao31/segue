# Segue

A native Mac app where you paste a link, choose video or audio, and download it; paste a playlist link and it downloads the whole playlist. Built for one person (Jai), for content they have the right to download.

## Direction (2026-12-02): a DJ practice companion
Jai is learning to DJ (Pioneer DDJ-FLX4, rekordbox). Segue keeps downloading music for practice and grows DJ tools around it.
Build order, chosen by Jai (updated 2026-12-03):
1. **Crate and Mix Finder.** Done. A library of tracks with BPM and key (musical name and Camelot code), filters, a Camelot wheel, and for any track a list of tracks that mix well with it, each with a plain reason. A practice-pair button. Downloads land in the Crate.
2. **Analyse our own tracks.** Segue detects key and BPM for every track it adds, on this Mac. No rekordbox import: rekordbox only exports a whole collection, so Jai chose analysis inside Segue instead.
3. **Learning.** A small glossary and short practice exercises for each pair.
4. **Sets.** Order a playlist by key and tempo flow and export it to rekordbox.
Segue plays audio, draws waveforms with 8-bar phrases, scores energy, and remembers practice. Out of scope for now: automatic cue points, daily backups, and any change to the rekordbox library (Segue only reads from it).

## Replaces
Save4K (and pasting links into websites or yt-dlp in Terminal).

## Main jobs
1. Paste a link, pick Video or Audio, and download it.
2. Paste a playlist link, see its items, choose all or some, and download them in bulk.
3. Watch a queue: progress, pause, cancel, retry, open the file in Finder.

## Data
- Download: url, title, thumbnail, kind (video or audio), format, quality, state, progress, file path, error, created date.
- Batch: playlist url, title, its Downloads, created date.
- Setting: save folder, default kind, default quality, concurrent downloads (decided by the agent: default 2).

## Shape
Sidebar window with Get Music (search and paste field + queue) and Crate, plus Settings. (History was removed; the sidebar returns with the Crate.) macOS 26 or later.
Local data (SwiftData). No accounts. Needs the internet to download, nothing else.
Runs yt-dlp and ffmpeg as child processes. Segue downloads yt-dlp itself on first launch and keeps it current from its official releases (auto-update downloader). ffmpeg is bundled or fetched the same way, with its license respected.

## System hooks
Drag a link onto the Dock icon or window; paste from the clipboard with one shortcut. No menu bar item, no CLI in version one.

## Reference
Save4K, used only to understand the feature set. No code, assets, branding or backend are copied.

## Look
Native Mac, system accent color, Liquid Glass sidebar and toolbar. Dark and light.

## Defaults (decided by the agent)
- Video: best available up to 1080p, MP4. Audio: MP3 at 320 kbps, or M4A as an option.
- Save to `~/Downloads/Segue`.
- Playlists: fetch the item list first, show checkboxes, then download in order.

## Not in version one
- Subtitles, thumbnails as separate files, and editing or converting existing files.
- Scheduling, following channels, and browser extensions.
- Accounts, licensing, quotas, sync, payments, and the App Store.
- Any bypass of site protections, logins, or paid or private content.

## Use note
Only download content you are allowed to: your own, Creative Commons, public domain, or where the site permits it. Downloading from some sites may breach their terms.
