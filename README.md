<img src="docs/images/icon.png" width="96" alt="">

# Segue

A native Mac app for practising DJing. Download music you are allowed to keep, find which tracks mix well, get hot cues set for you, and take it all to rekordbox with your playlists in place.

**[See what it does on the website](https://jairao31.github.io/segue/)**

> **Why this exists:** I built Segue to learn to DJ. The download feature is there only to get tracks to practise with. It is not meant for infringing copyright, for sharing or selling music, or for playing downloaded tracks in public or commercially. Please buy or license the music you perform with and support the artists.

Segue is a personal project. It runs on your Mac only: no account, no server, no analytics. This is version 1.0. It was called Grab until December 2026.

Album covers are blurred in all pictures here.

![Segue Home: songs picked to go with the Crate, a chip for each music folder, and the newest singles from artists in it](docs/images/home.png)

## Highlights

- **Find and hear music in one place.** Search YouTube Music or browse songs picked to go with your Crate, and listen before you download.
- **Key, BPM and energy** for every track, worked out on your Mac.
- **Know what to play next.** Pick a song and see what mixes well with it, and why.
- **Hot cues that set themselves.** Segue finds the start, build-up, drop, breakdown, second drop and mix out of each song, also when a live drummer drifts off the tempo.
- **One export to rekordbox.** Every folder arrives as a playlist, with the cues on the pads. [See how](#take-it-to-rekordbox).
- **Songs from a DJ set.** Paste the link of a set that lists its songs, check the match for each one, and download the ones you pick.
- **Practice that remembers.** Hard pairs come back the next day. Good ones wait longer.
- **Waveforms that say something.** Lows, mids and highs in three shades, every 8 bars marked, and where to start the next track.
- **Color you can mix by.** Songs and waveforms take the color of their musical key, so keys that go together look alike.
- **Your controller on screen.** Turn the knobs, push the faders and spin the wheels of a DDJ-FLX4, and read what each one does.

![Full Player: a large cover with the title, artist, key and BPM under it, and the song's waveform across the window behind it](docs/images/full-player.png)

| Hot cues | Export to rekordbox |
| --- | --- |
| ![Hot Cues for one song: its waveform with cues A to F, the time under the pointer, a pad for each cue, and a list of what each pad is for](docs/images/hot-cues.png) | ![Export to rekordbox, with a choice of one song, a folder, a playlist or the whole Crate with a playlist for each folder](docs/images/rekordbox-export.png) |

New here? Follow the [practice walkthrough](docs/STUDIO.md) or [try it with sample music](#try-it-with-sample-music).

| Songs in a DJ set | Practice |
| --- | --- |
| ![Songs found in a Lane 8 mixtape, each with its time, match and a checkbox](docs/images/set-finder.png) | ![Two decks with waveforms, phrase marks, the mix zone and step-by-step instructions](docs/images/practice.png) |

## What it does

**Home**
- Segue opens on songs picked to go with your Crate, from YouTube Music. No account needed, and songs you already have are left out. Click one of your folders at the top for songs that go with that folder, and see the latest singles in **New from Your Artists**.
- Search YouTube Music for songs, videos, albums, artists and playlists. Download one song, the ones you tick, or a whole album or playlist.
- Click a cover to hear a song before you download it. Click the arrow on the cover to download it.
- Press the records icon on any song, here or in the Crate, for **More Like This** (⌃⌘Y). The slanted arrow opens the song on YouTube Music, in the browser you pick in **Settings > General**.
- Songs you already have carry a mark with their folder, like **In House Mix**, and other versions have a mark too. Before a playlist downloads, Segue says how many of its songs you have, and one click gets only the new ones.
- **Save to** shows where new songs go, and you can change it for each download. **New Folder…** in the same menu makes a new one. Segue remembers the folder.

**Downloads**
- Paste a song or playlist link, or several links at once. Everything is saved as audio (MP3 or M4A).
- Download a whole playlist or only the tracks you pick, with pause, cancel and retry. When YouTube refuses a download, Segue tries again by itself. It asks before you quit halfway, and you can resume later.
- Press **Downloads** at the top for everything that runs or just finished. Click a playlist's name to see its songs; it stays open while they come in.
- Paste a link to a DJ set that lists its songs, check the match Segue found for each one, and download the ones you pick.
- Press **Show in Crate** on a finished song to see what mixes with it.

**Studio**
- See the next mix up close: when to start it, where the next song comes in, and how long both play. **Start Practice** takes you there.
- Pick up recently added songs, or a shelf for the moment, like warm up or peak time.

**Player**
- Play a song on any page. The player shows its waveform with phrase marks, and has loops, hot cues, speed and volume.
- Open the **Full Player** with the arrows in the player or ⌃⌘P. The song fills Segue's window, with its waveform moving behind the cover. Press Esc to go back to the page.
- When a song from the Crate ends, the next one in the list plays, with your search, filters and order. Studio > **Play Next Song in Crate** (⌃⌘N) switches it off.
- Press **Show in Crate** (⌃⌘L) to see what goes with the song that plays.

**Crate and Mix Finder**
- Keep your tracks in one library with BPM and key, shown as a note name and a Camelot code.
- Watch your music folder: tick the subfolders you want, and new songs in them join the Crate and are analysed by themselves. Rename or move a folder in Finder, and Segue follows it.
- Your folders stand beside the songs (⌃⌘E hides them). Click one to see only its songs. Play or select a song and its folder is marked.
- Make a folder with **+** above the list (⌥⇧⌘N): it is a real folder in Finder. Drag songs onto a folder to move them there, with their notes, cues and playlists. **File > Undo Move to Folder** (⌥⇧⌘Z) brings them back.
- See key, BPM and energy (1 to 10) for each track, with a "?" on keys to check by ear.
- Deleted songs in Finder? Segue notices and offers to take them out of the Crate in one click, with Undo. Songs in your playlists, sets and Good Mixes stay.
- Shelves for favourites, songs added today, warm up, peak time, missing files and exact copies.
- Edit genre, tags, energy and rating for several tracks at once.
- Choose a track to see what mixes well after it, and why, on a Camelot wheel.
- Add any song to a playlist, or make a new one, from the Crate.
- Save two songs that sound good together as a Good Mix, with a note. Segue shows it again when you pick either song.
- Tidy Crate: clean names like `03_Artist_-_Title_[FREE DL]_320kbps`, find songs added twice, and fill in missing genres. It changes what the Crate shows, never your files.

**Hot cues**
- Every analysed song gets suggestions on the pads A to F: start, build-up, drop, breakdown, second drop and mix out. They are the same in every song, so you always know where to press.
- Set your own with the pads or the keys 1 to 8, drag them by their letter, and name them. They snap to the beat. G and H are free for you.
- No analysis ever changes a cue you set. Segue's suggestions come back only when you ask for them.
- Point at a waveform to read the time there, up close to a tenth of a second.
- Every row of the Crate shows a small waveform with its cues, and **My cues** filters the songs with your own.

**Practice**
- See both songs on two decks. Everywhere else the player is about the one song you play.
- Get a pair that fits, or change either deck by searching. Tracks that fit the other deck come first, with the reason.
- Follow the steps for the blend, with the tempo change worked out and a session timer.
- Rate each mix and keep a note. A chart on the Studio page shows your weeks.
- Play any track with loops, speed, hot cues and jumps from phrase to phrase (⌥⌘← and ⌥⌘→).

**Learn**
- A Pioneer DJ DDJ-FLX4 on screen that you can use. Drag the knobs, faders and wheels, press the buttons and pads, and read what each one does and where it stands. It makes no sound.
- Hold SHIFT to see the second job of each control. **Reset Controls** (⌃⌘0) puts everything back.
- Short drills to do on the controller, using two tracks from your Crate.
- A searchable glossary. Switching tabs keeps your selected control, drill and glossary search. Use ⌥⌘1, ⌥⌘2 and ⌥⌘3 to switch, and ⇧⌘Return to toggle drill completion.

**Sets**
- Put tracks in order and see which joins are smooth, bold or risky.
- Generate a set for a length of time, or suggest an order, then practise any join.
- Export an M3U8 playlist, or a folder of numbered tracks with its playlist.

**Guide**
- New to Segue? The **Guide**, at the bottom of the sidebar, goes from an empty app to your first mix in six steps.
- It has a topic for every page, a key wheel to try out, help with problems, and the keyboard shortcuts. Search it for one word, or open it with ⌘?.

**Look**
- Segue takes the key color of the song that plays, or one accent color you pick.
- Choose System, Light or Dark in **Settings → Appearance**, or with ⌃⌥⌘1, 2 and 3.
- The jog wheel in the name turns while a song from your Crate plays, and the song's waveform runs past, faint behind the name. Both stay still with Reduce Motion on.

## Take it to rekordbox

Segue writes one file, `Segue.xml` in your Music folder, and rekordbox imports it. Segue never touches rekordbox's own database.

**Only the first time**, in rekordbox's Preferences:

1. Under **View > Layout**, tick **rekordbox xml**.
2. Under **Advanced > Database**, choose `Segue.xml` as **Imported Library**. Export once from Segue first, so the file is there.
3. Under **Analysis > CUE Analysis**, switch off **Set CUE during analysis**. Otherwise rekordbox adds a cue of its own to each song, often on pad G.

**Each time:**

1. In Segue, press **Export** over the Crate (⌥⌘X), choose **The whole Crate** and press **Export**. You can also send one song, a folder or a playlist.
2. In rekordbox, press the round arrow beside **rekordbox xml** and open **Playlists** under it. Each folder of your Crate is a playlist there.
3. Right-click a playlist and choose **Import Playlist**.

| Later | What to do in rekordbox, after a new export and the round arrow |
| --- | --- |
| You downloaded new songs | **Import Playlist** again, and **OK** when it asks to replace the list. Only the new songs are added and analysed. |
| You changed cues of songs that are there already | Select those songs under **rekordbox xml**, right-click and choose **Import To Collection**. It replaces their cues in rekordbox. |
| You set cues or ratings in rekordbox that must stay | Save your library there with **File > Export Collection in xml format**, and choose that file in Segue's export window before you export. |

The Guide in the app has these steps too, under **Hot Cues**.

## Explore the app

| Studio | Search |
| --- | --- |
| ![The next mix up close, with one song's waveform turning into the other's, then recently added tracks and shelves by energy](docs/images/studio.png) | ![Search results from YouTube Music with tabs for songs, videos, albums, artists and playlists, and a mark on songs that are here already](docs/images/song-search.png) |

| Crate and Mix Finder | Change a deck's track |
| --- | --- |
| ![Track library with its folders, covers, hot cues on small waveforms, keys, BPM and energy, and the tracks that mix well with the selected one](docs/images/crate.png) | ![Track list with the tracks that fit the other deck first, each with the reason](docs/images/track-picker.png) |

| Learn | Guide |
| --- | --- |
| ![A DDJ-FLX4 drawn on screen, with a knob turned and its job explained below](docs/images/learn.png) | ![The Guide's first page: six steps from an empty app to a first mix, with a button for each](docs/images/guide.png) |

**Light mode**

![Segue Studio in light mode](docs/images/studio-light.png)

These show the real app. The colors differ because they follow the key of the songs. Song titles and cover art belong to their owners. Segue also fits half a screen beside rekordbox.

## Requirements

- macOS 26 or later
- Xcode 26 or later (for Swift and the icon tools)

## Try it with sample music

Open Xcode once to finish installing its components. Then, in Terminal:

```bash
git clone https://github.com/jairao31/segue.git
cd segue
./tools/review.sh
```

This opens Segue with a temporary library, generated audio and simulated downloads. It installs nothing and does not touch an existing library. Quit it before installing. `./tools/review.sh --check` runs a short check instead and ends with `STUDIO PASS`.

## Build and install

To test your own files or real downloads, run the following from the checkout. This replaces the copy in your personal Applications folder. If you already use Segue, quit it and back up `~/Library/Application Support/Segue/` first.

```bash
./build.sh --open
```

The Swift package installs to `~/Applications/Segue.app`. Libraries, practice history and music stay on each Mac. Cloning the repository does not transfer them. Use **Add Music** to import local files.

On first launch Segue downloads [yt-dlp](https://github.com/yt-dlp/yt-dlp) (The Unlicense) and [FFmpeg](https://ffmpeg.org) (GPL 3 or later, built by [Martin Riedl](https://ffmpeg.martin-riedl.de)). Neither is included in this repository. Data is kept in `~/Library/Application Support/Segue/`.

After an update that improves the analysis, Segue checks your tracks again in the background. Keys and tempos you typed or locked stay as they are.

## YouTube Music

1. On **Home**, search for a song or paste a link, and pick something you have permission to save.
2. Play it if you want to hear it first, choose a format and the folder to save to, then download. Press **Show in Crate** when it is done.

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
- Phrase lines assume 4/4 music with a steady tempo. In songs with live drums they can drift, but Segue moves its cues onto the real beat where the drift is clear.
- A DJ set can only be split when its page lists the songs. Segue does not recognise songs by sound.
- YouTube may ask for a sign-in, more often on some networks. It also refuses some downloads at random. Segue tries up to five more times, then shows **Retry**.
- Suggested cues are estimates, so listen to them once. Segue learned the parts of a song from rekordbox's phrases in 962 songs. In a test on songs it had not learned from, the drop was exactly on the start of a phrase in 8 of 10 house songs and 2 of 3 Hindi ones. The first beat of the bar was right in 5 of 6 songs. Build-up and Mix out are the weakest. Songs longer than 12 minutes get none.
- rekordbox imports the cues only after a few clicks there, because Segue never changes rekordbox's own database.
- The import was tried in rekordbox 7 with a whole Crate of 170 songs in four playlists, and again after adding songs. The numbered folder of a set has not been tried there yet.
- When you move songs that rekordbox knows already, it still looks in the old folder. Let it find them with **File > Display All Missing Files > Auto Relocate** before you export again.
- Song search and suggestions use the same service as YouTube Music's own page. It is not an official one, so it can stop working until Segue is updated. Searches send the words you type. For You sends the names of a few tracks from your Crate, and More Like This the name of one song. Neither uses an account.
- Genre lookup asks MusicBrainz and only finds songs people have tagged there, so unreleased tracks and edits often get no genre. Only artist and title are sent.

## Fair use

Segue is for learning and private practice. That purpose alone does not give permission to download copyrighted music, and you are responsible for what you download. Only download content you are allowed to keep: your own, Creative Commons, public domain, or where the site permits it. Downloading from some sites may breach their terms. Segue does not bypass sign-ins, paywalls or private links.

Pioneer DJ, DDJ-FLX4 and rekordbox are trademarks of their owners. Segue is not affiliated with or endorsed by them.

## License

[MIT](LICENSE). It covers Segue's own code; yt-dlp and FFmpeg keep their own licenses. Titles are set in [Outfit](https://github.com/Outfitio/Outfit-Fonts), under the [SIL Open Font License](Fonts/OFL.txt).

---

Made with ♥ by [Jaiganesh Rao](https://github.com/jairao31) · [@dj.dampoo](https://www.instagram.com/dj.dampoo/) on Instagram
