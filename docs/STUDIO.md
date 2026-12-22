# Segue Studio · local review

## Start with a temporary library

On a Mac with full Xcode 26 or later selected, run these from the repository.

~~~sh
./tools/review.sh
./tools/review.sh --check
~~~

Each invocation builds this checkout into a fresh temporary directory, prints its path and runs with original synthetic tracks and simulated download tools. The first command opens the app for manual testing. The second runs seven checks and quits. The temporary folder contains the build, library and audio. Neither command installs Segue or opens your usual database. Choose a separate folder for anything you export. The generated loops are timing fixtures, not reference recordings for key detection.

The separate Segue Preview app prepared on this Mac uses an in-memory substitute for SwiftData because Command Line Tools lack the required macros. Preview sessions reset at quit. Download and tag tools are simulated, so use the provided tracks for practice. Exported files saved outside the preview folder stay on disk. Use folder export to keep copies of the sample audio. Playlist-only exports point at temporary files.

## Try this first

1. Open **Studio** with ⌘0. Press Play on Midnight Drive, drag the waveform and try a 16-beat loop. Switch screens while listening. The player previews one track at a time. Use rekordbox for live mixing.
2. Open **Crate** with ⌘2. Edit a track with ⌘I, mark it a favourite, change its tempo and key, lock the values and add tags. Search for a tag. Select two tracks and right-click to practise the pair or add both to a set.
3. Choose **Midnight Drive** and find **Glass Rooms** in Mix Finder. Open Practice and check the pitch correction of −0.79% for 127 → 126 BPM. Switch decks and compare. Start the timer, type a note and log an attempt. A low rating puts the tracks under Needs practice.
4. In **Review** (⌘6), choose a track, drag the waveform and save a timestamped note. Use its cue button to return. Peak and RMS are digital levels. Full-scale peaks are listening prompts, not proof of clipping.
5. In **Sets** (⌘4), generate a 30-minute set with ⌥⌘G. Pick an overlap length and tempo direction. Pin a track via its context menu, suggest an order and undo it. Export the notes and a folder with music. Check the playlist order and paths in rekordbox before relying on it.
6. Open **Downloads** with ⌘1. Use ⇧⌘B to paste individual YouTube links, one per line, into a named collection. Paste a playlist in the main field. Both flows use simulated tools in preview mode.

## Before using a real library

Run the full Swift test suite and temporary review on a Mac with Xcode. The normal build script replaces the installed app. Make a separate copy of the existing Application Support/Segue directory with Segue closed first.

On the first normal launch against an existing database, Segue makes a SQLite recovery copy named Segue.store.before-studio before opening SwiftData. The backup includes committed WAL pages. It is a one-time recovery point, not a recurring backup. Practice history is stored beside the database in Segue.store.practice.json. Music files remain external. To roll back, quit Segue, preserve the current directory, restore the pre-upgrade directory and run the prior app. Do not mix database sidecar files from different versions.

## Limits

- Key confidence describes how clearly one estimate beat another. It is not a probability. No claim of improved real-world key detection has been validated.
- Fit scores use key and tempo. Energy modes use manual ratings when available and tempo direction otherwise. The timer coaches based on elapsed time. It does not monitor controller input.
- Beat loops use the selected position and BPM. They are approximate, not sample-accurate or quantized. Automatic phrase, vocal and drop detection, MIDI control and live mix recording are outside this release.
- Set duration assumes 4/4 and the chosen overlap. Short tracks, missing values, repeated artists, and the available library can limit a generated set. Check actual timing by ear.
- Find copies checks byte-identical files. Different encodings of the same song can still appear. Relinking preserves set references and track notes.
- Real YouTube downloads, SwiftData migration, DDJ-FLX4 hardware and rekordbox import need a separate end-to-end check.
