# Segue: user stories

Source: `docs/BRIEF.md`. No research or screen index exists, so `Screens:` names the snapshot pages that will show each story. Snapshot pages: `home`, `home-playlist`, `history`, `settings`, `tools-setup`, `about`.

## M1 Core loop

Paste a link, pick video or audio, download it, and find the file. Data survives a restart.

### S-001 Set up the download tools on first launch
As the user, I open Segue for the first time and it fetches yt-dlp and ffmpeg so downloads can work.
Screens: tools-setup
Acceptance:
- [snap] A setup page shows "Getting ready" with a progress bar and the name of the tool being fetched.
- [unit] The fetcher saves each tool under the app's Application Support folder and marks it executable.
- [unit] A failed fetch reports an error and offers Retry; no half-written file is left behind.
- [self] After setup, `yt-dlp --version` and `ffmpeg -version` both run from the saved paths.
UX:
- Flow: first launch -> setup page "Getting ready" -> Downloader, then Converter fetched -> Home opens by itself. Error -> Retry. Quit at any time is safe and resumes next launch.
- Surface: inline state of the main window that replaces Home until the tools exist (nothing else works without them); no modal.
- States: loading "Getting the Downloader…" then "Getting the Converter…" with a determinate bar; error "Unable to get the Downloader. Check your connection, then try again." with Retry; done opens Home.
- Words: "Getting ready", "Retry"; the sidebar is disabled during setup.
- Access: Retry is the default button (Return); VoiceOver reads the step and percent.
- [manual] On a fresh Mac with internet, first launch fetches the real yt-dlp, ffmpeg, and ffprobe, and Home opens. Tried on 2026-12-02 with the real hosts: yt-dlp 2026.11.23 and ffmpeg 9.1 fetched, checked, and run.
Status: done

### S-002 Paste a link and see what it is
As the user, I paste a link into the field on Home and see its title, thumbnail, and length.
Screens: home
Depends: S-001
Acceptance:
- [snap] The Home page shows a link field with a Paste button; with a valid link it shows a preview row with thumbnail, title, and duration.
- [unit] A watch URL, a short URL, and a URL with tracking parameters all resolve to one video id.
- [unit] An invalid or unsupported link returns a clear error value, not a crash.
- [self] Pasting a known short test link fills the preview within 15 seconds.
UX:
- Flow: Command-V, Paste Link button, or typing in the field -> preview row appears (thumbnail, title, length) -> Download enabled. Escape or the clear button empties the field.
- Surface: inline on Home, above the Queue (changes what is already on screen).
- States: empty field shows "Paste a link" with a Paste Link button; loading shows a small spinner and "Looking up link…" after half a second; error "This link isn't supported. Check it and try again." under the field; too long titles truncate with the full title in a tooltip.
- Words: "Paste Link", placeholder "Paste a link", tooltip on the clear button "Clear the link (⎋)".
- Access: the field has focus on launch; VoiceOver label "Link".
Status: done

### S-003 Choose video or audio
As the user, I switch between Video and Audio before downloading.
Screens: home
Depends: S-002
Acceptance:
- [snap] A segmented control reads Video | Audio; the chosen one is selected in both light and dark.
- [unit] The choice maps to yt-dlp arguments: Video to best up to 1080p MP4, Audio to MP3 at 320 kbps.
- [unit] The last choice is remembered after a restart.
UX:
- Flow: after the preview appears, choose Video or Audio -> Quality menu updates to match -> Download.
- Surface: inline segmented control beside the Quality menu (changes one value on screen).
- States: default is the last choice used; Audio hides picture-size options and shows MP3 and M4A.
- Words: "Video", "Audio", "Quality"; tooltip "Choose whether to save picture and sound or sound only".
- Access: Control-Tab moves between controls; VoiceOver reads "Video, selected, 1 of 2".
Status: dropped (S-065: Segue is for music only)

### S-004 Download one link
As the user, I press Download and the video or audio is saved to my folder.
Screens: home
Depends: S-003
Acceptance:
- [snap] A queue row shows the title, a progress bar, speed, and time left while it downloads.
- [unit] yt-dlp progress lines parse into percent, speed, and ETA.
- [self] A short Creative Commons test video downloads as an MP4 file in the save folder.
- [self] An audio download produces an MP3 file with the title as its name.
UX:
- Flow: Download button, or Return in the link field -> a Queue row appears at once -> progress bar, speed, time left -> row shows Done.
- Surface: inline Queue row on Home; no sheet or alert.
- States: Queued, Downloading with bar and "12.4 MB/s · 1 min left", Converting (bar becomes indeterminate), Done with file size; empty Queue shows nothing extra below the field.
- Words: "Download", "Queued", "Downloading", "Converting", "Done"; tooltip on Download "Save this link to your Save folder (↩)".
- Access: Return starts the Download; progress is announced to VoiceOver every 10 percent.
- [manual] A short Creative Commons video downloads as MP4 and as MP3 with the real tools. Tried on 2026-12-02 with Big Buck Bunny (Blender, CC-BY): MP3 (10 MB) and 480p H.264 MP4 (39 MB), both valid with ffprobe.
Status: done

### S-005 Cancel a download
As the user, I cancel a running download and its partial file is removed.
Screens: home
Depends: S-004
Acceptance:
- [snap] A running row shows a Cancel button; after cancelling it shows "Cancelled".
- [self] After cancel, the yt-dlp process is gone and no partial file remains.
UX:
- Flow: Cancel button on a running row (or Escape with the row selected) -> process stops -> partial file removed -> row shows "Cancelled" with Retry.
- Surface: inline button on the row; no confirmation, because nothing the user kept is lost.
- States: Cancelling shows a small spinner for under a second; Cancelled stays in the Queue until cleared.
- Words: "Cancel", "Cancelled"; tooltip "Stop this download and remove the unfinished file".
- Access: Escape cancels the selected row; VoiceOver announces "Cancelled".
Status: done

### S-006 See an error and retry
As the user, I see a plain reason when a download fails and I can retry it.
Screens: home
Depends: S-004
Acceptance:
- [snap] A failed row shows a short message and a Retry button.
- [unit] Common yt-dlp errors (private video, unavailable, no network) map to short human messages.
- [self] Retry on a failed test row starts a new attempt for the same link.
UX:
- Flow: Download fails -> row turns to a failed state with a short reason -> Retry -> a new attempt starts on the same row.
- Surface: inline on the Queue row, next to the problem.
- States: error text examples: "This video is private.", "This video is unavailable.", "No internet connection."; unknown errors show "Download failed. Retry, or update the Downloader." and a Details link that shows the raw message.
- Words: "Retry", "Details"; no blame wording.
- Access: Retry is reachable with Tab; the reason is read before the button.
Status: done

### S-007 Open a finished download in Finder
As the user, I click "Show in Finder" on a finished row.
Screens: home
Depends: S-004
Acceptance:
- [snap] A finished row shows "Done", the file size, and a Show in Finder button.
- [self] The button reveals the saved file in Finder.
UX:
- Flow: Done row -> Show in Finder (button, double-click, or context menu) -> Finder opens with the file selected.
- Surface: inline button on the row plus a context-menu item.
- States: if the file was moved or deleted, the row shows "File not found" and disables Show in Finder.
- Words: "Show in Finder", "Done · 48 MB"; tooltip "Reveal the file in Finder (⌘R)".
- Access: Command-R shows the selected file in Finder; VoiceOver reads "Show in Finder".
Status: done

### S-008 Keep downloads after a restart
As the user, I quit and reopen Segue and my queue and history are still there.
Screens: home, history
Depends: S-004
Acceptance:
- [unit] Downloads save to SwiftData and load again with the same fields.
- [unit] A download that was running when the app quit comes back as "Interrupted" with Retry.
- [self] Quit and relaunch shows the same rows.
UX:
- Flow: quit while downloading -> relaunch -> Queue and History are back; running downloads appear as Interrupted with Retry. No prompt on quit.
- Surface: no new surface; restores Home and History as they were.
- States: Interrupted row shows "Interrupted" and Retry; if the data cannot be read, an alert says "Unable to load your downloads." with "Start Fresh" and "Quit".
- Words: "Interrupted", "Retry", "Start Fresh".
- Access: the previous selection is restored; focus lands on the link field.
Status: done

## M2 Playlists

Paste a playlist, choose items, and download them in bulk.

### S-009 Recognize a playlist link
As the user, I paste a playlist link and Segue tells me it is a playlist and how many items it has.
Screens: home-playlist
Depends: S-002
Acceptance:
- [snap] The preview row shows the playlist title, "Playlist · N items", and a View items button.
- [unit] A playlist URL, and a watch URL that carries a playlist, are told apart; the watch URL asks which one to use.
- [self] A known small public playlist reports the right item count.
- [manual] 2026-12-02: the real Downloader read Blender Studio's "Grease Pencil" playlist (2 items) and Segue saved both as MP3 files, with no partial files or running tools left.
Status: done

### S-010 Choose which playlist items to download
As the user, I tick or untick items in a playlist before downloading.
Screens: home-playlist
Depends: S-009
Acceptance:
- [snap] A sheet lists items with thumbnail, title, duration, and a checkbox, with "Select all" and "Select none".
- [unit] The selection state keeps order and reports the count of chosen items.
- [snap] The Download button reads "Download N items".
Status: done

### S-011 Download a whole playlist in bulk
As the user, I press Download and every chosen item is queued and downloaded.
Screens: home-playlist, home
Depends: S-010, S-004
Acceptance:
- [snap] The queue shows one batch row with "3 of 12 done" and an overall bar; expanding it shows each item.
- [unit] N chosen items create N downloads that share one batch.
- [self] A 3-item test playlist produces 3 files.
Status: done

### S-012 Run a few downloads at once
As the user, I set how many downloads run together and the rest wait their turn.
Screens: home, settings
Depends: S-011
Acceptance:
- [unit] With a limit of 2 and 5 queued items, never more than 2 run at once.
- [snap] Waiting rows show "Queued".
- [snap] Settings has a stepper for "Downloads at once" from 1 to 4, default 2.
Status: done

### S-013 Pause and resume the whole queue
As the user, I pause all downloads and resume them later.
Screens: home
Depends: S-012
Acceptance:
- [snap] A toolbar Pause button toggles to Resume; rows show "Paused".
- [self] After resume, paused downloads continue and finish.
Status: done

### S-014 Retry only the failed items in a batch
As the user, I retry just the items that failed in a playlist.
Screens: home-playlist
Depends: S-011, S-006
Acceptance:
- [snap] A batch with failures shows "2 failed" and a "Retry failed" button.
- [unit] Retry failed requeues only failed items, not finished ones.
Status: done

## M3 Settings and tools

### S-015 Choose the save folder
As the user, I pick where downloads are saved.
Screens: settings
Depends: S-004
Acceptance:
- [snap] Settings shows the current folder path and a Choose button.
- [unit] The default is `~/Downloads/Segue`, created on first use.
- [self] After choosing a new folder, a download lands there.
Status: done

### S-016 Choose default quality and format
As the user, I set my default video quality and audio format.
Screens: settings
Depends: S-003
Acceptance:
- [snap] Settings has a Video quality menu (Best, 1080p, 720p, 480p) and an Audio format menu (MP3 320, MP3 128, M4A).
- [unit] Each choice maps to the right yt-dlp arguments.
Status: done

### S-017 Keep yt-dlp up to date
As the user, I see which yt-dlp version I have and update it when sites change.
Screens: settings
Depends: S-001
Acceptance:
- [snap] Settings shows "yt-dlp 2026.12.02", a "Check for update" button, and the last check time.
- [unit] A newer release tag than the installed one is detected; an equal one is not.
- [unit] An update downloads to a temp file, is checked, then replaces the old one; a failure keeps the old one.
- [self] "Check for update" runs without error and reports the version.
Status: done

### S-018 Update automatically in the background
As the user, I let Segue check for a new yt-dlp once a day and update it when a download fails because the site changed.
Screens: settings
Depends: S-017
Acceptance:
- [snap] Settings has a toggle "Update automatically" that is on by default.
- [unit] The daily check does not run twice within 24 hours.
- [unit] A failure that looks like an extractor change triggers one update and one retry, not a loop.
Status: done

## M4 History

### S-019 Browse past downloads
As the user, I open History and see everything I downloaded.
Screens: history
Depends: S-008
Acceptance:
- [snap] History lists rows with thumbnail, title, kind, size, and date, newest first.
- [snap] An empty History shows a short message and a Paste a link button.
Status: dropped (the History page was removed on request)

### S-020 Search and filter history
As the user, I search by title and filter by Video, Audio, or Failed.
Screens: history
Depends: S-019
Acceptance:
- [snap] A search field and a filter menu sit in the toolbar.
- [unit] Search ignores case and accents; filters combine with search.
Status: dropped (the History page was removed on request)

### S-021 Delete from history
As the user, I remove an entry, and I can choose to delete its file too.
Screens: history
Depends: S-019
Acceptance:
- [snap] The context menu has "Remove from history" and "Remove and move file to Trash".
- [unit] Removing an entry never touches the file; the second option moves it to Trash.
- [self] Moved files appear in the Trash.
Note: now in the context menu of rows on Home ("Remove from List", "Download Again"); the History page is gone.
Status: done

### S-022 Download again from history
As the user, I download an item again with the same settings.
Screens: history
Depends: S-019
Acceptance:
- [snap] The context menu has "Download again".
- [self] It adds a new queue row for the same link and options.
Note: now in the context menu of rows on Home ("Remove from List", "Download Again"); the History page is gone.
Status: done

## M5 Polish

### S-023 Paste with one shortcut
As the user, I press Command-V on Home and the link is pasted and previewed.
Screens: home
Depends: S-002
Acceptance:
- [snap] The Edit menu shows "Paste Link" with its shortcut.
- [self] With a link on the clipboard, the shortcut fills the field and loads the preview.
Status: done

### S-024 Drop a link onto the window or Dock icon
As the user, I drag a link from the browser onto Segue and it is pasted.
Screens: home
Depends: S-002
Acceptance:
- [snap] While dragging over the window, a "Drop link to add" overlay shows.
- [manual] Dragging a link from Safari onto the Dock icon opens Segue with that link filled. Not tried: Segue registers the segue:// scheme and opens links it is handed, but macOS may not offer the Dock drop for web links.
Status: done

### S-025 Show Dock progress and notify when done
As the user, I see overall progress on the Dock icon and a notification when a batch finishes.
Screens: home
Depends: S-011
Acceptance:
- [self] The Dock icon shows a progress bar while downloads run.
- [manual] Not tried by hand (needs notification permission): a notification says "12 downloads finished" when a batch completes while Segue is in the background.
Status: done

### S-026 Empty states, window size, and menu commands
As the user, I find a clear Home on first run, and every action is in the menu bar.
Screens: home, about
Depends: S-004
Acceptance:
- [snap] An empty Home shows one line of help and the paste field; no empty list frame.
- [snap] The About page shows the name, version, and the yt-dlp and ffmpeg versions with their licenses.
- [self] File and Edit menus hold Paste Link, Download, Cancel, and Show in Finder.
Status: done

### S-027 App icon
As the user, I see a Segue icon in the Dock and Finder.
Screens: about
Depends: S-004
Acceptance:
- [snap] The icon renders in light, dark, and tinted looks.
Status: done

## M6 DJ Crate

Source: the DJ direction in `docs/BRIEF.md`. Snapshot page: `crate` (the Mix Finder is the panel beside the list).

### S-028 Add tracks to the Crate from a folder
As the user, I choose a folder of music and its tracks appear in the Crate with title, artist, BPM, and key read from their tags.
Screens: crate
Acceptance:
- [unit] Key and BPM tags (initial key, BPM) are parsed from the tool's tag output; a missing tag gives no key or no BPM, never a wrong one.
- [self] Adding a folder with three stub tracks lists three Tracks; adding the same folder again adds none.
- [snap] A track without a key shows "No key" in the key column.
Status: done

### S-029 Import a rekordbox collection
Dropped on 2026-12-03: rekordbox exports the whole collection, not a playlist, and Jai prefers analysis inside Segue (see Later).
Status: dropped

### S-030 See the Crate with keys in both notations
As the user, I see every Track with its key as a name and a Camelot code, coloured by the code.
Screens: crate
Depends: S-028
Acceptance:
- [unit] Every musical key name (Em, F#m, Ab, Bbm, C...) maps to its Camelot code, including sharps and flats of the same note.
- [snap] The key column reads "Em · 9A" and the cell is tinted by wheel position, in light and dark.
Status: done

### S-031 Filter and search the Crate
As the user, I filter by key, tempo range, and genre, and search by title or artist.
Screens: crate
Depends: S-030
Acceptance:
- [unit] Filters combine; an empty filter shows everything; search ignores case and accents.
- [snap] Reset clears every filter.
Status: done

### S-032 Filter by clicking the Camelot wheel
As the user, I click a key on the wheel and the list shows that key and its compatible neighbours.
Screens: crate
Depends: S-031
Acceptance:
- [snap] The wheel shows 24 keys; the chosen key and its compatible keys are highlighted.
- [self] Choosing 8A lists only Tracks in 8A, 7A, 9A, and 8B.
Status: done

### S-033 Find tracks that mix with the selected one
As the user, I select a Track and see the Tracks that fit it, each with a plain reason and its tempo difference.
Screens: crate
Depends: S-030
Acceptance:
- [unit] From (n, L): same key; (n-1, L) and (n+1, L) with wrap from 12 to 1; (n, other letter) are Compatible. Energy Boost is (n+2, L). Jaws Mix is (n-5, L). Pay Attention is (n-3, L).
- [unit] Results rank Compatible first, then by smallest tempo difference; a tempo difference over 6 percent is flagged.
- [snap] Each row reads like "7A · one step down, smooth · +2 BPM".
Status: done

### S-034 Pick a Practice Pair
As the user, I press one button and get two Tracks that are easy to beatmatch and compatible in key.
Screens: crate
Depends: S-033
Acceptance:
- [unit] A pair has tempos within 3 percent and compatible keys; with no such pair the answer says so.
- [self] The button never returns the same Track twice.
Status: done

### S-035 Finished downloads land in the Crate
As the user, a finished audio download appears in the Crate by itself.
Screens: crate
Depends: S-028
Acceptance:
- [self] A finished stub audio download adds one Track; Download Again does not add a second copy of the same file.
Status: done

### S-036 Two pages in the sidebar
As the user, I switch between Downloads and Crate in a sidebar.
Screens: crate, home
Acceptance:
- [snap] The sidebar lists Downloads and Crate; the toolbar and menu show View commands for both.
Status: done

Not tried by hand: reading tags from files that rekordbox wrote with "Write the value to the ID3 tag" on. The tag names (TBPM, TKEY) were checked against the real probe tool on a file made with them.

## Dropped

- The Review page (listening back to a recorded mix). Removed on request on 27 December 2026. Commit `5b43289` still has it.
- Accounts, licenses, plans, and daily quotas: Save4K's business model, not a personal app's need.
- Premium, Stripe and PayPal flows, and Messages or Support pages: vendor features.
- Embedded browser and "Following" channels: out of scope for version one.
- Studio (editing and converting existing files): out of scope for version one.
- Subtitles and separate thumbnail files: out of scope for version one.
- Telemetry and crash reporting (Sentry): not needed for a one-person app.
- White-label brands and multiple backends: not needed.
- Any bypass of site protections, logins, or paid or private content: not built.

## M7 Analyse our own tracks

### S-037 Analyse music as it joins the Crate
As the user, I add music and Segue works out its key and BPM when the file has none.
Depends: S-028
Acceptance:
- [self] A track whose tags hold both values is not analysed; one without them gets a key and BPM; one that cannot be read stays blank.
- [self] Analysis never overwrites a key or BPM that is already there; Analyse Again replaces them.
- [unit] Steady dance loops at 100, 124, 128 and 140 BPM, and Am and E chords, give the right BPM and Camelot key.
- [snap] The Key and BPM cells show "Analysing…" while a track is being looked at.
Status: done

### S-038 Add music files or a folder, or drop them
As the user, I add single files, several files, or a folder with Add Music… (⇧⌘O) or by dropping them on the Crate.
Status: done

### S-039 Clear the Crate
As the user, I choose Clear Crate and confirm in an alert (Clear Crate or Cancel); every track leaves the Crate and my music files stay.
Acceptance:
- [self] The alert comes first and nothing is removed until confirmed.
- [snap] clear-crate-alert-light.png and -dark.png.
- The filter button is named Reset Filters; it is disabled while no filter is on.
Status: done

## M8 Learn

### S-040 Learn page with the DDJ-FLX4 deck guide
As the user, I open Learn (⌘3) and click any control on a picture of my Pioneer DJ DDJ-FLX4 to see what it does. S-080 makes the controls move.
Acceptance:
- [unit] Every control has a unique id, sits inside the picture, and overlaps no other.
- [snap] learn-light.png and learn-dark.png.
Status: done

### S-041 Guided drills
As the user, I follow ten short drills (find the beat, beatmatch, bass swap, key-safe transition, phrase, hot cues, loops, filter) and tick them off. Drills that need two tracks use the Practice Pair.
Status: done

### S-042 Glossary
As the user, I search a glossary of DJ words, filter by group, and jump between related terms.
Acceptance:
- [unit] Related links point to real terms; search finds by name and text.
Status: done

## M9 Sets

### S-043 Plan a set
As the user, I make a set, add tracks from the Crate (⌥⌘S, the context menu, or Add Tracks), drag them into order, and see how each join will sound.
Acceptance:
- [unit] Joins are smooth, bold or risky by key move and tempo gap.
- [self] Adding makes Set 1, never twice, move, remove, delete keep the tracks.
- [snap] sets-light.png and sets-dark.png.
Status: done

### S-044 Suggest an order
As the user, I press Suggest Order and the set starts at the slowest track and keeps every join as smooth as it can.
Acceptance:
- [unit] No risky joins when a smooth order exists.
Status: done

### S-045 Export a set as a playlist
As the user, I save a set as an .m3u8 playlist and open it in rekordbox.
Acceptance:
- [unit] The file has an extended M3U header, a line per track, and skips tracks without a file.
- [manual] Open the file in rekordbox and check the tracks load.
Status: done (rekordbox loading not yet tried)

### S-046 Practise a join
As the user, I choose Practise on a join and the Learn drills open with those two tracks.
Status: done

### S-047 Export a set as a folder
As the user, I export a set as one folder holding numbered copies of its tracks and a playlist, so I can drag the folder into rekordbox and the paths match.
Screens: sets-light.png, sets-dark.png
Acceptance:
- [unit] Copies are named "01 Artist - Title.ext" in set order, safe for any folder, with no duplicate names.
- [unit] The folder playlist points at the copies.
- [self] The export makes a new folder (a second export makes another), copies every track, writes the playlist, and leaves the originals alone.
- [snap] The Sets toolbar has an Export menu with Playlist File and Folder with Music.
Status: done

### S-048 The app is called Segue
As the user, I open Segue and find the Crate, sets, download history, and settings I had when it was called Grab.
Acceptance:
- [unit] The database, tools, and settings are copied once, and Grab's folder is left as it was.
- [unit] Settings already made in Segue are not overwritten.
Status: done

### S-049 Clean messy track names
As the user, I open Tidy Crate and clean names like "03_Nova_Lane_-_Midnight_Drive_[FREE DL]_320kbps" into "Nova Lane - Midnight Drive".
Screens: tidy-names-light.png, tidy-names-dark.png
Acceptance:
- [unit] Source junk (free download, promo, kbps, links), track numbers and underscores go; remix and version words stay.
- [unit] A title that starts with a number ("99 Problems") keeps it.
- [unit] A track with no artist is split at "Artist - Title"; a track with an artist keeps it.
- [self] Clean Names changes only the Crate, keeps the old names, and Restore Names brings them back.
- [snap] The Names tab lists each new name over the old one.
UX:
- Flow: Crate toolbar Tidy Crate or Crate menu, Tidy Crate… (⌥⌘T) -> Names tab -> Clean N Names (Return) -> Restore Names (⌥⇧⌘T) undoes
- Surface: sheet (a short task that finishes or cancels)
- States: empty "Names Look Clean"
- Words: "Clean 2 Names", "Restore Names"
Status: done

### S-050 Find songs added twice
As the user, I see which songs are in the Crate more than once and remove the extra copy.
Screens: tidy-duplicates-light.png, tidy-duplicates-dark.png
Acceptance:
- [unit] A messy copy matches the clean one, ignoring case, accents and punctuation.
- [unit] Different versions (Radio Edit, Extended Mix) and lengths more than 3 seconds apart are not duplicates.
- [self] Removing a copy takes it out of the Crate and leaves the file alone.
- [snap] The Duplicates tab groups copies with length, location, Show in Finder and Remove.
UX:
- Flow: Tidy Crate -> Duplicates tab -> Show in Finder to compare, Remove from Crate on the copy to drop
- Surface: same sheet, second tab
- States: empty "No Duplicates"
Status: done

### S-051 Fill in missing genres
As the user, I ask Segue to find the genre of tracks that have none.
Screens: tidy-genres-light.png, tidy-genres-dark.png
Acceptance:
- [unit] The genre is the most-used specific tag of a strong match; the artist must match; broad tags only when nothing else exists.
- [self] Only tracks with an artist and no genre are looked up; a genre already there is never replaced; only artist and title are sent.
- [snap] The Genres tab says what is sent and where, before anything is sent.
- [self] A lookup that fails says MusicBrainz could not be reached, not that no genre was found.
UX:
- Flow: Tidy Crate -> Genres tab -> Find Genres (one song a second, Stop at any time)
- Surface: same sheet, third tab
- States: empty "Every Track Has a Genre"; progress "Looking up 3 of 12…"; result "Found 5 of 12 genres."
- Words: "Find Genres", "Stop"
Status: done

### S-052 Resume a playlist after quitting
As the user, I quit in the middle of a playlist and carry on the next time.
Acceptance:
- [self] Unfinished downloads are marked, half-made files are removed, and Resume finishes them.
- [manual] Quitting with running downloads asks first. Closing the window keeps them going.
Status: done

### S-053 See energy and trustworthy keys
As the user, I see each track's energy and which keys need a check by ear.
Screens: crate-light.png, crate-dark.png
Acceptance:
- [unit] A loud, busy track scores higher than a calm one.
- [self] Older automatic keys are replaced once; keys and energy someone chose stay.
Status: done

### S-054 See phrases on the waveform
As the user, I see every 8 bars and where the music changes, and jump between them.
Screens: practice-light.png, practice-dark.png
Acceptance:
- [unit] Phrases start where the music changes.
- [snap] Both decks show their waveform with the mix zone shaded.
Status: done

### S-055 Practise what was hard
As the user, I get badly rated pairs back and see my progress by week.
Screens: practice-dark.png, studio-light.png
Acceptance:
- [unit] A hard pair is due the next day. Every good attempt waits longer, up to 90 days.
- [self] Next Pair opens a due pair first.
Status: done

### S-056 Change a deck's track by searching
Screens: track-picker-light.png, track-picker-dark.png
Acceptance:
- [snap] Tracks that fit the other deck come first with the reason. Search covers title and artist.
Status: done

### S-057 Edit several tracks at once
Screens: batch-editor-light.png, batch-editor-dark.png
Acceptance:
- [self] Empty fields stay as they are, and tags are added without repeats.
Status: done

### S-058 Get the songs of a DJ set
As the user, I paste a link to a DJ set and download the songs I pick.
Screens: set-link-light.png, set-finder-light.png, set-finder-dark.png
Acceptance:
- [unit] Songs are read from chapters or the description, timed or numbered.
- [self] Unknown songs are marked, covers are not chosen, and the chosen songs land in a collection named after the set.
Status: done

### S-059 Go from a download to its track
As the user, I press Show in Crate on a finished song and see what mixes with it.
Screens: home-light.png, home-dark.png
Acceptance:
- [self] The Crate opens with the track selected, filters cleared and the Mix Finder open.
- [self] On a playlist or DJ set, the Crate shows only its songs.
- [self] A removed track comes back. Videos have no Show in Crate.
UX:
- Flow: Show in Crate on the row, its context menu, or Command-L -> the Crate scrolls to the track -> Mix Finder lists matches
- States: while the key is being found, the Mix Finder says matches show in a moment
Status: done

### S-060 Watch my music folders
As the user, I pick my main music folder and tick the subfolders to watch. New songs there join the Crate and are analysed.
Screens: watched-folders-light.png, watched-folders-dark.png
Acceptance:
- [unit] Only new songs in ticked folders join. Folders made later count. Accents in names match.
- [self] A new song is noticed by itself. A moved song keeps its notes. A removed song stays out until added by hand.
- [self] Analyse All Tracks Again adds new songs first and leaves unticked folders alone.
UX:
- Flow: Crate > More, File menu, Settings, or Shift-Command-M -> main folder suggested from the Crate -> tick folders -> Watch and Add 30
- Surface: sheet (one task to finish or cancel)
- States: looking through folders; no folders; "No new songs" after a check that finds nothing
Status: done

### S-061 Keep songs in playlists
As the user, I search a song and add it to a playlist, or make a new playlist with the song in it.
Screens: playlist-light.png, crate-light.png
Acceptance:
- [self] A new playlist starts with the song. A name that is taken adds to that playlist. A song is in a playlist once.
- [self] Songs in a playlist stay when the Crate is cleared. Deleting a playlist keeps the songs.
- [snap] A tick marks the playlists that hold the song already.
UX:
- Flow: Crate > select a song > Add to Playlist (Mix Finder, context menu, or Shift-Command-L) -> pick a playlist, or New Playlist… -> name -> "Added to Sunset" under the title
- Surface: menu for an existing playlist, alert with one field for a new name, sidebar page to come back to
- States: empty playlist with Add Tracks…
Status: done

### S-062 Note two songs that mix well
As the user, I save two songs that sound good together, with a note, and see it again when I pick either one.
Screens: playlists-light.png, good-with-light.png, crate-light.png
Depends: S-061
Acceptance:
- [self] The same two songs are saved once, in either order. A second save never loses the note.
- [self] The thumb takes a mix without a note out again; one with a note opens Good Mixes instead.
- [self] Undo brings back a removed mix with its note.
- [snap] The Mix Finder shows Your Good Mixes above its own suggestions.
UX:
- Flow: Good With… on a song (Shift-Command-G) -> search the other song -> optional note -> Save Good Mix. Or the thumb on a suggestion or in Practice, or Control-Command-G for the decks
- Surface: sheet to pick the second song; the note is edited in place on the Playlists page
- States: "No Good Mixes" with Open Crate
Status: done

### S-063 Skip songs I already have, in any folder
As the user, I download a playlist and get only the songs that are not on this Mac yet.
Screens: duplicate-alert-light.png, home-light.png
Acceptance:
- [unit] A song counts as owned by its link, or by its name with a length within 2 seconds. A shared title alone does not count.
- [self] Songs in other folders are found. Download New leaves them out.
- [self] Skip Duplicates takes them out of a list that is already waiting. No file is touched.
UX:
- Flow: Download -> "You already have 85 of these 1497 songs", with the folders -> Download 1412 New (Return). For a waiting list: Skip Duplicates on the header, the File menu, or Shift-Command-K -> message with the number
- States: nothing to skip says so
Status: done

### S-064 Search YouTube Music and download a song
As the user, I type a song's name in Get Music, see what YouTube Music has, and download from the list.
Screens: song-search-light.png, song-search-dark.png, duplicate-elsewhere-light.png
Acceptance:
- [unit] Words are told apart from links ("will.i.am" is a name). Artist, album, length and cover are read from the answer.
- [self] Nothing is searched until Return. Songs on this Mac already have a mark (S-088). Ticked songs download together and the results stay up.
- [self] Download on a song that is on this Mac, in any folder, asks first and names the folder. Skip and Show in Crate download nothing.
- [self] When the page does not answer, the Downloader searches instead, with titles only.
- [snap] Long names are cut short. Rows show Download, progress, or Show in Crate once downloaded from these results.
UX:
- Flow: Shift-Command-F or click the field -> type -> Return -> Download on a row, or tick several and Command-Return -> progress on the row -> Show in Crate. Escape or Done goes back to the downloads
- Surface: the results take the place of the queue on the page (a list people work through)
- States: "Searching YouTube Music…"; "No songs found for “x”. Check the spelling, or paste a link."; "Unable to search YouTube Music. Check your internet connection and try again."; Retry on a failed row; "You already have “x”" with Download Again, Show in Crate, Skip
- Words: the page is called Get Music (it was Downloads); button "Search", then "Download 2 Songs"
Status: done

### S-065 Music only
As the user, I get songs and nothing else, so there is no choice between video and audio anywhere. Older stories that mention video are replaced by this one.
Screens: home-light.png, song-search-light.png, settings-general-light.png
Acceptance:
- [self] Every download is audio and joins the Crate. A video from an older version stays a file and does not join; one that never finished comes back as a song.
- [unit] Choices saved by an older version still load.
- [snap] Get Music, the playlist window and Settings show one Format menu.
Status: done

### S-066 Get suggestions from my Crate
As the user, I open Get Music and see songs that go with the music I have, ready to download. No account.
Screens: home-light.png, home-dark.png, downloads-light.png, suggestions-offline-light.png
Acceptance:
- [unit] Suggestions take turns between the songs they come from, and no song comes twice. Seeds come from different artists.
- [self] Songs in the Crate are not suggested. A refresh without internet keeps the shelves and says why.
- [self] A card downloads its song and For You stays open.
- [snap] Shelves, the Downloads tab and the offline page show in light and dark.
UX:
- Flow: Command-1 -> For You -> Download on a card -> progress on the card -> Show in Crate. Refresh (Control-Command-R) uses other tracks
- Surface: For You and Downloads are two parts of the page, below the search field. A link or playlist download opens Downloads (Option-Command-L)
- States: "Finding songs that go with your Crate…"; "No Suggestions Yet" with Add Music to Crate…; "Unable to reach YouTube Music. Check your internet connection and try again." with Try Again
- Words: "Picked for You", "More Like “x”"
Status: done

### S-067 Play a song before I download it
As the user, I click the cover of a suggested or found song to hear it, so I only download what I like.
Screens: song-playing-light.png, song-playing-dark.png, song-unplayable-light.png, song-search-light.png
Depends: S-064, S-066
Acceptance:
- [unit] The stream's address and length are read from the Downloader's answer.
- [self] A click plays, a second click pauses, the end stops. Nothing is saved. A song that cannot play says why.
- [snap] The cover shows play, pause or a spinner. The bar has the position, volume and Download.
- [snap] Beside Download the bar has the folder the song goes to, with the Watched Folders to choose from. It is the same choice as Save to.
UX:
- Flow: click a cover -> spinner -> song plays, bar at the bottom -> drag to a drop -> Download, or click another cover. Space pauses, Option-Command-Period closes
- Surface: the bar where the Crate's player sits. Only one song plays at a time
- States: spinner while it loads; "Unable to play this song. Check your internet connection and try again."
- Access: every cover is a button named "Play <title>"
Status: done

### S-089 Play a song from a pasted link
As the user, I paste a link and play the song from its cover, before I decide to download it.
Screens: home, playlist-sheet, song-playing
Depends: S-067
Acceptance:
- [unit] The link's video, title and artist become a song that plays. "Reznik - Topic" shows as "Reznik".
- [snap] The cover of a pasted song, and of each song in a linked playlist, has a play mark. A song that is here has its mark there too.
Status: done

### S-090 A card for a song I already have
As the user, I click "In Melodic" and see the file I have, listen to it, and go to the Crate only when I want to.
Screens: owned-card
Depends: S-088
Acceptance:
- [snap] The card opens at the mark with the cover, name, key, BPM, folder, length, format and the day it was added.
- [self] Listen plays the file that is here and pauses it. The page stays.
- [self] Show in Crate closes the card and selects the song. The results stay.
UX:
- Surface: popover at the mark (a few facts tied to one control). A click outside closes it, and the song goes on
- Words: "You already have this song", "You have another version", "Listen", "Show in Crate"
Status: done

### S-091 Both times at the left of the player
As the user on a wide screen, I read where the song is and how long it is in one place.
Screens: crate-playing, song-playing, full-player, practice
Acceptance:
- [snap] Every player shows "1:26 / 6:12" at the left end of its wave or line, and nothing at the right end.
Status: done

### S-068 See everything a search finds
As the user, I search once and go through songs, videos, albums, artists and playlists, with more of each as I scroll.
Screens: song-search-light.png, album-search-light.png, artist-page-light.png, artist-page-dark.png
Depends: S-064
Acceptance:
- [unit] Albums, artists and playlists are read from the answer. The rest of a list is told apart from the rest of the page.
- [self] More songs join the list, none twice, and ticks stay. Another kind searches with the same words.
- [self] An album opens into all its songs. Download All makes one group. Back returns to the results.
- [snap] Long names are cut short. An artist shows albums above the songs.
UX:
- Flow: type -> Return -> Songs, Videos, Albums, Artists, Playlists (Option-Command-4 to 8) -> scroll for more -> open a row -> Download on a song, or Download All… -> Back (Command-[) or Escape
- Surface: the same list on the page. An opened album takes its place, with Back
- States: "Loading more…"; "No albums found for “x”. Check the spelling, or look for something else."; "Unable to open this. Check your internet connection and try again." with Try Again
- Words: "Download All…" asks "Download all 14 songs?"
Status: done

### S-069 Always know where a song goes
As the user, I see which folder a song is saved in when I click Download, and I can change it then, without being asked every time.
Screens: save-notice-light.png, save-notice-dark.png, save-moved-dark.png, downloads-light.png
Depends: S-015
Acceptance:
- [unit] The folder used last comes first, once. Folders with the same name are told apart.
- [self] Download says where the song goes. Change Folder moves it, running or finished, and new downloads follow.
- [self] A moved song keeps its Track and notes. A file with the same name is never replaced.
- [self] A waiting song goes to the folder it was clicked for, also when the Save folder changes later.
- [snap] "Save to" sits beside Format. The message fits above the player, also in a small window.
UX:
- Flow: Download anywhere -> "Saving “x” to House" for 8 seconds -> nothing to do, or Change Folder -> pick -> "Moved “x” to House". The message stays while the pointer is on it
- Surface: a message over the bottom of the page, never a question. "Save to" is a menu with the ticked Watched Folders and nothing else. Any other folder: File > Choose Save Folder… (Control-Command-O). Without Watched Folders the menu has recent folders and Choose Other Folder…
- States: "Unable to move the file to “x”. Check that you can write to that folder."
- Words: "Save to", "Change Folder", "Move To" on a download (Control-Command-M), "Queued for House", "Done · 8.3 MB · in House"
Status: done

### S-070 See a download's progress where I started it
As the user, I tick songs in the search results and watch each one download there, and a random refusal by YouTube does not bother me.
Screens: song-search-light.png, song-downloading-light.png, song-downloading-dark.png
Depends: S-064, S-066
Acceptance:
- [snap] A search row shows the same words and bar as the Downloads list, with Cancel. A card and the player show a small bar.
- [unit] Only a refused address (error 403) is tried again.
- [self] A refused download gets a new address by itself, up to five times, and then says why it failed.
UX:
- Flow: Download, or tick and Command-Return -> "Downloading · 2.4 MB/s · 4 s left" and a bar in the row -> Show in Crate
- Surface: the row's second line, in place of the artist while it runs
- States: "Queued for House", "Converting", "YouTube refused this download. Try again in a few minutes." with Retry
Status: done

### S-071 See and hear the pair, everywhere
As the user, I see the two songs I am mixing: on the Practice page the player has Deck A and Deck B, how they overlap, and their colors in the whole window. S-073 changed where it shows.
Screens: studio-dark.png, studio-light.png, practice-dark.png, crate-light.png, sets-dark.png, learn-dark.png
Depends: S-034, S-070
Acceptance:
- [snap] Glass player, flat sidebar and cards, key colors, in light and dark, also at 760x560. Pages keep their layout.
- [unit] The blend puts B where A lets go. A click finds the song and the moment under the pointer.
- [self] The Practice Pair is on the decks. Swap Decks and Put on Deck change it. The window takes the key colors.
- [snap] crate-search: with 1,800 songs, playing and swapping freeze no longer than before the new look.
UX:
- Flow: point at a track in the Crate -> A or B (Control-Command-A, Control-Command-B) -> the Practice page's player shows both -> click a waveform to play from there -> Swap Decks (Control-Command-X), Good Mix, or Practise
- Surface: the floating player on the Practice page. A track put on an empty deck gets its best match on the other: a Good Mix first, else the first safe one in the Mix Finder
- States: closed with ✕ until the next song or pair
- Words: "Put on Deck A", "Swap Decks"
- Access: Reduce Motion stops the color fade; Reduce Transparency makes cards solid
Status: done

### S-072 A sleek, even window
As the user, I see one calm look on every page: no bright or black side, no 3D parts, and the same buttons everywhere. In Get Music I download a song from its cover.
Screens: home-dark.png, song-search-dark.png, song-downloading-dark.png, sidebar-hidden-dark.png, crate-dark.png, good-with-light.png
Depends: S-071
Acceptance:
- [snap] The page has nearly the same lightness from edge to edge, and the sidebar is a little darker. No line beside the sidebar.
- [snap] Buttons, menus, tabs, and fields on pages and sheets have Segue's flat look with plain text, in light and dark, also at 760x560.
- [snap] Each cover in For You has a download mark in its corner. It turns into a ring, then a tick.
- [snap] With the sidebar hidden, its button sits over the page.
UX:
- Flow: point at a cover -> the arrow in the corner -> a ring fills, "42%" under the title -> a tick and "Show in Crate"
- Surface: the cover (cards) and the end of the row (search results)
- States: waiting (clock), paused, downloading (ring), done (tick), failed ("Not downloaded", the mark tries again)
- Words: tooltip "Download to “House”", "42%. Click to cancel", "Show in Crate"
- Access: the mark reads "Download to “House”, <title>"; the same actions are in the context menu
Status: done

### S-073 One song in the player, one look in full screen
As the user, when I play a song on any page, the player is about that song only. The two-song view is on the Practice page. The app looks the same in a window and in full screen.
Screens: crate-playing-dark.png, practice-dark.png, full-crate-dark.png, name-playlist-dark.png, track-editor-dark.png, settings-general-dark.png
Depends: S-071, S-072
Acceptance:
- [self] On the Crate, Studio, Get Music, and Sets the player has one song, and that song lights the window.
- [self] On Practice the player has the pair on the page. A song from outside the pair plays on its own there too, and the pair comes back when it is closed.
- [self] No page has a system toolbar. Clicks in the top bar reach the page. The window buttons are in the middle of the bar.
- [snap] full-screen: the pages look as they do in a window, with no gray bar.
- [snap] Switches, steppers, sliders, search, questions, and Settings have Segue's own look.
UX:
- Flow: Play on a song -> cover, title, key, BPM, and its whole waveform -> click the waveform to go there -> close with ✕
- Surface: the floating player; the top bar is part of each page
- States: no player when nothing plays, except the pair on Practice
- Words: "Hide Sidebar" (Control-Command-S), "Hide Mix Finder" (Control-Command-I), "Search Crate" (Command-F)
- Access: every control of our own speaks as a system switch, stepper, or slider. Return and Escape work in every question
Status: done

### S-074 See one of my folders in the Crate
As the user, I pick one of my watched folders above the Crate, and the list shows only the songs in it.
Screens: crate-folder-dark.png, crate-filters-dark.png, crate-multi-dark.png, studio-dark.png
Depends: S-060
Acceptance:
- [unit] The menu has the ticked folders in Finder's order. Unticked folders are left out.
- [self] A new folder shows up by itself, an empty one too. A deleted folder leaves the menu, and the Crate shows all tracks.
- [self] Songs in the folders inside a folder count.
- [snap] A long folder name is cut on the button. In a small window nothing overlaps.
- [snap] The song in the Mix Finder has one row of actions: Listen in words, then favourite, playlist, Good With and edit as icons with tooltips. With more tracks selected, one button edits them together.
- [snap] Studio's Up next card looks like the other cards. It zooms in on the mix, where one song's bars turn into the other's, and says when to start it, where the next song starts, and how long both play. Your progress stays beside it, with long titles too (`studio-long-titles`).
UX:
- Flow: Crate > All folders -> pick a folder -> All folders or Reset Filters
- Surface: menu (changes one value on screen). "Watched Folders…" at its end changes which folders are listed
- States: only "All folders" when nothing is watched; "No Matches" for an empty folder; a filter that Show in Crate made is a pill with ✕
- Words: "All folders", "Songs not in a subfolder", "Edit the track's details (⌘I)"
- Access: VoiceOver "Folder, House Music"
Status: done

### S-075 Recognize Segue in the Dock and in its window
As the user, I find Segue by its jog wheel: in the Dock, in the sidebar and in Settings > About.
Screens: studio-dark.png, settings-about-dark.png
Depends: none
Acceptance:
- [snap] The icon is a flat wheel with an orange dot on black. It reads at 16 pt, tinted and clear (`tools/icon_review.sh`).
- [snap] The sidebar shows the wheel and "segue" in one weight, in light and dark.
- [snap] The wheel's dot has the key color of the song that plays.
- [snap] While a song from the Crate plays the wheel turns, bars ring it on the beat, and the next seconds of the song come in faintly behind the name (`name-live`). Paused or closed, they go away.
- [snap] The live name takes under 10% of one processor core (`APP_SNAPSHOT_PAGES=name-cost tools/snap.sh`), and nothing while no song plays.
- [self] A song that is not downloaded yet leaves the name still.
- [manual] With Reduce Motion the name stays still.
UX:
- States: rest (also for a song that is not downloaded), playing, Reduce Motion (rest)
- Access: VoiceOver "Segue"
Status: done

### S-076 Read titles in Segue's own font
As the user, I see titles and big numbers in a font that matches the name, and small text stays easy to read.
Screens: studio-dark.png, sets-dark.png, learn-dark.png, settings-about-dark.png
Depends: S-075
Acceptance:
- [self] The font loads from the app, with its license beside it.
- [snap] Page, card and section titles and big numbers are in Outfit. Song names, lists and buttons are in the system's font.
- [self] Titles in other alphabets show in the system's font, with no empty boxes.
Status: done

### S-077 Choose light or dark mode for Segue
As the user, I pick System, Light or Dark in Settings > Appearance, so Segue can be dark while my Mac is light.
Screens: settings-appearance-light.png, settings-appearance-dark.png
Acceptance:
- [self] System follows the Mac, and is the choice until I pick another. Light and Dark change every window at once.
- [snap] The choice sits above the accent color, in Segue's own control.
- [manual] View > Appearance has the same three, with ⌃⌥⌘1, 2 and 3. The choice stays after a restart.
Status: done

### S-078 See who made Segue
As someone who uses Segue, I see who made it and can find them online.
Screens: settings-about-light.png, settings-about-dark.png
Acceptance:
- [snap] Settings > About says "Made with ♥ by Jaiganesh Rao", with GitHub and Instagram buttons.
- [self] The heart grows with the loud parts of the song that plays.
- [manual] The buttons open the browser. About Segue in the app menu opens this page. With Reduce Motion the heart stays still.
Status: done

### S-079 Go from the song that plays to the songs that mix with it
As the user, I play a song on any page and press Show in Crate in the player to see what goes well with it.
Screens: studio-playing-dark.png, studio-playing-light.png
Depends: S-073
Acceptance:
- [snap] The player has a small Show in Crate button beside its controls. In a small window it is an icon.
- [self] It selects the song in the Crate, clears the filters and opens the Mix Finder. The song stays in the player.
- [self] It hides when the Crate shows that song already, and on Practice, where the player shows the pair.
- [manual] Studio > Show Playing Song in Crate does the same, with ⌃⌘L.
Status: done

### S-080 Move the controls of the DDJ-FLX4 on the Learn page
As the user, I turn the knobs, push the faders, spin the wheels and press the buttons of the controller on screen, and read what each one does. No songs are needed.
Screens: learn-dark.png, learn-moved-dark.png, learn-shift-dark.png, learn-moved-light.png
Depends: S-040
Acceptance:
- [unit] Knobs and faders stop at their ends and click into the middle. The text says the position as the controller has it: −26 to +6 dB, tempo in percent.
- [unit] Play turns that deck's wheel. A hand on it stops it. CUE stops the deck.
- [unit] One pad mode at a time. In HOT CUE a pad keeps its light until SHIFT deletes the cue. OUT needs IN first.
- [unit] The level meters follow TRIM and not the channel fader, as on the controller.
- [snap] With SHIFT down, controls without a second job go dim, and the second job is easier to read.
- [snap] A deck and its channel have the key color of the song on that deck. What both share is black or white.
- [manual] Dragging feels smooth. With Reduce Motion the wheels turn only by hand.
UX:
- Flow: ⌥⌘1 or Learn -> drag or click a control -> its name, position and job show below -> double-click puts it back -> Reset Controls puts back all of them
- Surface: the page itself (changes something already on screen)
- States: start, moved, SHIFT, playing (wheel and meter)
- Words: "Reset Controls", tooltip "Put every control back where it started (⌃⌘0)"
- Access: ↑ and ↓ move the chosen control, ← and → choose the next one, Return presses it. VoiceOver reads the name and the position, and can adjust it.
Status: done

### S-081 Fill the window with the song that plays
As the user, I press a button in the player and the whole window is about the song: its cover, its name, and the song as a big wave behind them. A small button brings me back.
Screens: full-player-dark.png, full-player-light.png, full-player-paused-light.png
Depends: S-073, S-079
Acceptance:
- [snap] The cover is in the middle, then the title, one line with artist, key and BPM, where the song is, and five buttons. The wave has the key color and keeps clear of them.
- [snap] A long title ends in "…" and does not move anything. Paused, the wave is low.
- [self] Escape, ⌃⌘P and Minimize Player bring the page back. The song goes on.
- [self] Show in Crate, another page, and closing the song leave it too. The pair on Practice does not have it.
- [self] The window keeps its size and place. It does not go to full screen.
- [snap] The buttons are always visible. They do not fade.
UX:
- Flow: player button, ⌃⌘P, Studio > Full Player -> the song fills the window -> Escape, ⌃⌘P or the button at the top right -> the same page as before
- Surface: over the page, in the same window (one thing to look at, nothing to edit)
- States: playing, paused, no waveform yet, no cover in the file
- Words: "Full Player", "Minimize Player", tooltip "Fill the window with this song (⌃⌘P)"
- Access: Space plays, ⌥⌘← and ⌥⌘→ go one phrase. VoiceOver can change the position. With Reduce Motion the wave stays still.
Status: done

### S-082 Clear songs whose files I deleted
As the user, I delete songs in Finder and Segue offers to take them out of the Crate, all at once.
Screens: missing-songs-dark.png, missing-songs-light.png, missing-removed-dark.png, missing-ask-light.png
Depends: S-060
Acceptance:
- [unit] Nothing counts as missing while the main music folder is away. Songs on a drive that is not connected do not count.
- [self] Deleted songs are noticed by themselves. A song that moved to another watched folder keeps its notes and is not missing.
- [self] Remove takes them all out. Songs in a playlist, set or Good Mix stay, and the line says how many.
- [self] Undo brings them back with notes, cues, rating and favourite. A file that comes back later joins again.
- [self] The line can be closed. It comes back when another song goes missing.
- [snap] In a small window the words wrap and the buttons stay whole.
UX:
- Flow: delete in Finder -> "5 songs are missing" over the Crate's list -> Remove -> "Removed 5 songs" with Undo
- Also: Crate > More or File > Remove Missing Songs… (⌃⌥⌘⌫) looks again and asks first
- Surface: a line on the page (nothing to decide right now); a question for the command
- States: nothing missing (no line); "No missing songs"; "Can't find your music folder"; all missing songs are in use
- Words: "Show", "Remove", "Undo", "Undo Remove Missing Songs" (⌥⌘Z)
Status: done

### S-083 Remove the Review page
As the user, I don't see a page I don't use.
Acceptance:
- [snap] The sidebar has no Review. The other pages keep their order and shortcuts.
- [manual] Marks, cue jumps and levels still work from the flag menu in the player.
Status: done

### S-084 Every song gets its details, and a tempo I can trust
As the user, I fill the Crate with two thousand songs at once, and every one has its artist, length, key and tempo.
Acceptance:
- [self] Helper tools that finished leave no open files behind. (They did, and after about 1,200 songs in a row every tool failed.)
- [self] When Segue opens, a song that came in without its details gets them, and one that could not be analysed is tried again.
- [unit] The tempo is exact, also between whole numbers. It no longer sticks to values like 139.68.
- [self] A better tempo replaces only what an older Segue worked out. Typed and locked values, and ones from the file, stay.
- [manual] Checked against rekordbox on 2,018 songs: 93 in 100 have the same tempo (84 before), 96 in 100 the same or its exact double or half (89 before). The key is unchanged: 20 of 24 songs the same.
Status: done

### S-085 Keys closer to rekordbox
As the user, I see the same key in Segue as in rekordbox more often, and a "?" where Segue is likely wrong.
Acceptance:
- [unit] A minor and E major chords give 8A and 12B.
- [self] A key an older Segue worked out is replaced by the better one. A key that was typed or came with the file stays.
- [manual] Checked against a rekordbox export of 2,016 songs: on songs left out of the learning, 78 in 100 have the same key (73 before) and 92 in 100 one that mixes with it (91 before).
- [manual] Of the keys with a "?", about 6 in 10 differ from rekordbox. Of the others, 8 in 10 are the same.
Status: done

### S-086 Lows, mids and highs in the waveform
As the user, I see the lows, mids and highs of a song in three shades of its key color, and the name stays easy to read.
Screens: crate-playing, full-player, name-live
Acceptance:
- [unit] A bass tone, a voice tone and a hat tone each land in their own band.
- [snap] The player and the Full Player show three shades. On dark the highs are the lightest, on light the darkest.
- [snap] The wave in the logo is faint behind the name and strong after its last letter. The ring around the wheel keeps one color.
- [snap] On the Practice page each deck keeps its color, as before.
- [self] The bands of a quiet part are lower than those of a loud one.
- [manual] Reading a song takes about 0.05 seconds longer.
Status: done

### S-087 See the beat you hear
As the user, I see at a glance that the moving wave is the song I hear: each kick and each drop hits when I hear it.
Screens: name-live, full-player
Acceptance:
- [snap] In the logo the brightest bar, right after the name, is what you hear. The next beats come in from the right, and heard ones go away behind the name.
- [snap] In the Full Player the bars touch the cover as you hear them and come out on its other side.
- [self] A bar stands on every kick, and it is taller than the bar after it.
- [self] The ring around the wheel jumps on a kick and rests before it. The bars and the player's line keep their size.
- [manual] Checked on 60 songs: of the 54 with a clear kick, the bars were within 0.04 seconds of it in 49 near the start and 51 near the end.
Status: done

### S-088 See which songs I already have
As the user, I see in every list of songs which ones are on this Mac already and in which folder, so I never get the same song twice into rekordbox.
Screens: song-search, playlist-page, artist-page, playlist-sheet, duplicate-list
Acceptance:
- [unit] The same song is found under other spellings: guests in the title, "Official Audio", "&" for a comma. Two artists of one label are not mixed up.
- [unit] A remix, an extended mix or another length is another version, never the same song.
- [self] A song that is here has a mark with its folder. A click opens its card (S-090).
- [self] The question before a list downloads names the folders and how many songs each has.
- [snap] Rows of songs that are here are dimmed. A playlist says how many you have, and its number of songs once.
- [manual] Checked on a Crate of 2,060 songs: each one was recognised, and 106 pairs were other versions of one song.
UX:
- Flow: Search, or open an album, artist or playlist -> "In Melodic" on the row -> click -> its card (S-090). Download All -> one question: "You already have 14 of these 60 songs" -> Download 46 New (Return), Download All 60, or Cancel
- Surface: inline on the row; on a cover in For You; a question when songs would be here twice
- States: "In Melodic"; "Other version in House", in outline and not dimmed; all here: "You already have all 12 songs"
- Access: the mark is a button that reads "You already have this song, in “Melodic”. Show details"
Status: done

### S-092 Rename a music folder without losing track of it
As the user, I rename or move a folder in Finder, and Segue uses the new name everywhere.
Screens: none, only names change
Depends: S-060, S-069, S-082, S-088
Acceptance:
- [unit] A file follows the closest folder that moved. An unticked folder stays unticked under its new name.
- [self] Songs keep their notes and cues, no song joins twice, and the marks and the question before a download have the new name.
- [self] Save to and running downloads follow their folder. The old folder is not made again.
- [self] The main folder is followed too. One that was renamed before Segue remembered it is found by its songs, next to its old place.
- [self] While the main folder is away, Download says so and makes no empty copy of it.
UX:
- Flow: rename in Finder -> nothing to do in Segue
- States: "Your music folder is now “#DJ”"; "Segue can't find your music folder “#DJ”. Connect its drive, or choose it again in Crate > Watched Folders."
Status: done

### S-093 More songs like one song
As the user, I press the records icon on any song and get songs that go with that one, instead of with the whole Crate.
Screens: more-like, home, song-search, crate-folders
Depends: S-066, S-088
Acceptance:
- [self] From a track in the Crate, or a song in Get Music, a list of songs like it opens. Songs that are here already are left out.
- [self] Back goes to the list before, or to the same track in the Crate, with its search and filters.
- [self] Without internet, the list says why and has Try Again.
- [snap] The icon is on every song: in For You, in results, in the Crate and beside the selected track.
UX:
- Flow: records icon, right-click > More Like This, or Control-Command-Y -> list in Get Music -> play, download, or ask again on a song in it -> Back (Command-[)
- Surface: a page in Get Music, like an album or a playlist
- States: loading; "YouTube Music has no songs to go with this one."; "You already have every song YouTube Music suggests for this one."
- Access: each button reads "More Like <title>"
Status: done

### S-094 The next song plays by itself
As the user, I play a song in the Crate, and when it ends the next one in the list plays.
Screens: crate-playing
Acceptance:
- [unit] The song below is next. The last song ends the list. When the list changed and the song is no longer in it, the list starts from its top.
- [self] The list is the one on screen: search, filters, folder and order count.
- [self] A song without its file is skipped. A song started on another page has no next one.
- [self] The selection goes along, unless another track is selected.
- [snap] The song in the player has a mark on its cover and its name in the accent color.
UX:
- Flow: play a song in the Crate -> it ends -> the next one plays. Studio > Play Next Song in Crate (Control-Command-N) or the Crate's ... menu switches it off
Status: done

### S-095 Folders beside the songs
As the user, I see my watched folders beside the Crate's songs and click one to see its songs, like in a file manager.
Screens: crate-folders, crate-folder, crate-folder-menu
Depends: S-069
Acceptance:
- [self] Each folder says how many songs it has, with the ones in its subfolders.
- [snap] The columns of the list all stay in view beside the folders.
- [snap] In a window without room for them, or when they are hidden, the menu above the list has the folders.
UX:
- Flow: click a folder -> its songs; All Songs -> everything. Right-click > Show in Finder. View > Hide Folders in Crate (Control-Command-E)
Status: done

### S-096 Open a song in YouTube Music
As the user, I press the arrow on a song in Get Music and its page opens in my browser, where I save it to my own playlist.
Screens: home, song-search
Acceptance:
- [self] The song's page on YouTube Music opens, and the song pauses in Segue, because the page starts to play.
- [snap] The arrow is on every card of For You and every song in the results, and the titles keep their room.
- [manual] The browser is signed in, so Save to Playlist works there.
UX:
- Flow: arrow on a song, right-click > Open in YouTube Music, or Control-Command-U for the song that plays -> browser
- Access: each button reads "Open <title> in YouTube Music"
Status: done

### S-097 One solid player, with the icons of the song
As the user, I read the player at a glance over any page, and go from the song I hear to songs like it. In Get Music I also go to its page on YouTube Music.
Screens: song-playing, song-downloading, crate-playing, studio-playing, practice
Depends: S-093, S-096
Acceptance:
- [snap] Nothing of the page shows through the player or the message above it, in light and dark.
- [snap] Get Music and the Crate have everything on one center line, over the width of the page: cover, name, play, the time and the line of the song, and all other controls together in the right corner. YouTube Music is in Get Music only: the user saves a song to a playlist when finding it.
- [snap] In the smallest window every icon still fits, and the line of the song goes below.
Status: done

### S-098 Open links in the browser I choose
As the user, I have two browsers and pick the one where I am signed in to YouTube Music. Every link in Segue opens there, and the Mac's default stays as it is.
Screens: settings-general
Depends: S-096
Acceptance:
- [snap] Settings > General has "Open links in", with the Mac's default and its name first, then every browser on this Mac.
- [self] The browsers are found by themselves, each one once. Until one is picked, links go to the Mac's default.
- [self] A picked browser that is no longer on this Mac gives way to the Mac's default.
- [manual] The arrow on a song, an album in the search, and GitHub and Instagram in About all open in the picked browser.
Status: done

### S-099 See which folder a song is in
As the user, I play or select a song in All Songs and see at once which of my folders it is in.
Screens: crate-folders, crate
Depends: S-095
Acceptance:
- [snap] The song's folder gets an outline and a filled icon in the column. The folder that is open keeps its own look.
- [snap] The panel of the selected song names the folder under its key and BPM, also when the column is hidden.
- [self] The mark follows the song last played or selected, and goes along when the next song plays by itself. In an open folder, a selected song from another folder gives way to the one that plays.
- [self] A song in a deeper folder names the watched folder it is in. A song outside them has no mark.
- [self] A click on the name shows that folder's songs, with the song still selected.
UX:
- Flow: click a song -> its folder is marked. Folder name in the panel, right-click > Show Folder of Song, or Option-Command-E -> the folder's songs
Status: done

### S-100 Start on Home
As the user, I open Segue and see songs to discover, like on YouTube, for my whole Crate or for one of my folders. Home was called Get Music before.
Screens: home-for-you, home-folder, home, song-search, downloads
Depends: S-066, S-091
Acceptance:
- [self] Segue opens on Home, the first page in the sidebar. No field has the cursor by itself.
- [snap] One slim field at the top takes words and links. Format, folder and Download show when a link or results need them.
- [self] A folder's chip suggests songs from that folder's own songs and saves new downloads there. For You brings back the folder from before, unless another one was chosen by hand.
- [snap] The first shelf is a grid of two rows over the page's width, with Show More. The chosen chip is always in view.
- [unit] [self] New from Your Artists has up to two singles of this or the last year for some of the artists with the most songs.
- [self] The end of the page brings more shelves from other songs. No song comes twice. It stops when the songs run out.
- [self] A folder without songs says so.
- [snap] Downloads is a button at the top with the number that is not finished. It opens over search results, and Back brings those back.
UX:
- Flow: open Segue -> click a folder or stay in For You -> play, download, scroll for more. Shift-Command-] and [ step through the folders
- Surface: the page itself. Save to is always at the right of the chips
Status: done

### S-101 Refresh and scroll Home without waiting
As the user, I click Refresh and see at once that Segue looks for songs, and Home scrolls without stopping.
Screens: home-loading, home-for-you, home-scroll
Depends: S-100
Acceptance:
- [self] Refresh, a folder's first load and the first load show the loading page: empty covers and what Segue looks for. It always ends.
- [self] A refresh that fails brings the old songs back and says why.
- [snap] A new shelf coming into view does not stop the scrolling: at most two steps of a pass take over 33 ms (home-scroll).
- [snap] A card looks the same with and without the pointer on it.
- [self] When the sidebar comes back or the window gets smaller, the covers make room. Nothing goes under the sidebar.
- [self] A click on a card at rest, like one while the page still glides, does what the button drawn there does.
UX:
- Flow: Refresh -> loading page -> new songs from the top
- States: loading "Finding Songs for You"; failed: the old songs with the reason above them
- Access: the empty covers stand still with Reduce Motion; VoiceOver reads the title and the line below it
Status: done

### S-102 See the songs added today
As the user, I click Added today in the Crate to see only the songs that came in today.
Screens: crate-today
Depends: S-031
Acceptance:
- [self] It shows the songs added to the Crate since midnight, by download or from a watched folder. A song from last night is not there.
- [snap] The chip stands before Last 7 days, and works together with the search, the BPM and the folder.
UX:
- Flow: Crate -> Added today -> All tracks or Reset Filters
- Surface: a chip in the row that is there (changes what the list shows)
Status: done

### S-103 Read how Segue works
As the user, or someone new to Segue, I open the Guide to see what the app can do and how.
Screens: guide, guide-<topic>, guide-search, guide-nothing
Depends: S-100
Acceptance:
- [snap] Start Here goes from an empty app to a first mix in six steps. Each step has a button that goes there.
- [snap] Every page has a topic, and there is one for keys and colors with a wheel to click, one for problems, and one for the shortcuts.
- [self] Every shortcut in the Guide is in the menus with the same keys, and every button leads to its page.
- [unit] The search finds items with every word, titles first.
UX:
- Flow: Guide in the sidebar, Help > Segue Guide, or How Segue Works on an empty Home -> a topic -> its page, or the next topic
- Surface: a sidebar page (people come back to it), at the bottom with Settings, so no other page moves
- States: nothing found "Nothing Found"; in a small window the topics are a menu in the bar
- Words: "Guide", "Start Here", "Next: Crate"
- Access: ⌘6 and ⌘? open it, ⌥⌘/ shows the shortcuts
Status: done

### S-104 Set hot cues
As the user, I put up to eight hot cues in a song, on the pads A to H, like on the controller.
Screens: hot-cues, hot-cues-empty
Depends: S-031
Acceptance:
- [snap] Hot Cues is the third tab beside Mixes Well and Bold Moves. It shows the song up close and as a whole, eight pads, and the open cue with its name.
- [self] An empty pad takes the place of the song, on the nearest beat. A pad with a cue plays from it. So do the keys 1 to 8, but a field gets its numbers.
- [self] A cue can be dragged by its letter, moved a beat at a time, named, and deleted with Undo.
- [self] Marks from before are cues now.
- [snap] The player and the decks show the cues with their letters, in the key's color.
UX:
- Flow: Crate -> song -> Hot Cues -> play or click the waveform -> pad. The pad opens the cue for its name and place
- Surface: a tab in the panel that is there (it is about the selected song)
- States: no cues "Set here" on each pad; while Segue looks "Looking for good places…"; deleted "Cue C deleted" with Undo
- Words: "Hot Cues", "Snap to Beat", "Suggest Cues", "Suggested by Segue", "Set by you"
- Access: Cues menu, ⇧⌘C opens the tab, ⌃⌘← and → move the cue
Status: done

### S-105 Get hot cues with every analysis
As the user, I download a song and find its cues set when it is analysed.
Screens: hot-cues
Depends: S-104
Acceptance:
- [self] The first analysis and every later one set Start, Build-up, Drop, Breakdown, Drop 2 and Mix out, always on the same pads. A pad stays empty when the song has no such place.
- [self] It never changes a cue the person set, moved or named. A deleted suggestion stays away until Suggest Cues.
- [unit] The beat and the first beat of the bar are found by weights learned from rekordbox's own beats.
UX:
- Flow: none; Analyse Again and Analyse All Tracks Again do it too
- States: outlined letter for a suggestion, filled for the person's own
Status: done

### S-106 Export songs with their cues to rekordbox
As the user, I send one song, a folder, a playlist or the whole Crate to rekordbox, all at once, with the hot cues.
Screens: export, export-first, export-done
Depends: S-104, S-105
Acceptance:
- [self] The file has the chosen songs with their cues in one playlist. It is always the same file, and rekordbox opens.
- [unit] Cues, loops, ratings and beats of the chosen library file stay. A suggestion never replaces a cue set in rekordbox, except its own "1.1Bars", and goes on a bar of rekordbox's beats.
- [self] Songs without cues or without a file are left out and counted. So are songs that rekordbox has in an old folder, unless someone ticks to send them anyway.
- [self] The library file is still found after a rename in Finder.
- [manual] The first test file arrived in rekordbox 7.3 with names, colors and places. Open: what an import does to a cue that was moved or deleted in Segue after an earlier import.
UX:
- Flow: Hot Cues, Cues menu, or a right-click on songs or a playlist -> Export to rekordbox… -> choose what -> Export -> the three steps in rekordbox -> Done
- Surface: a sheet (a few choices, then it is finished)
- States: no cues yet, no library file, songs in an old folder, done
- Words: "Export to rekordbox", "Your rekordbox library", "Ready for rekordbox"
- Access: ⌥⌘X, Return exports, Escape cancels
Status: done

### S-107 Understand the pads, start over, and see cues in the list
As the user, I see what each pad is for, bring back Segue's cues after I spoiled them, and see in the Crate which songs have cues.
Screens: hot-cues, hot-cues-empty, hot-cues-ask, crate-cues, crate-cues-panel, crate-own-cues
Depends: S-104, S-105, S-106
Acceptance:
- [snap] A list at the end of the Hot Cues tab says what A to H are for. An empty pad has the name of its job.
- [snap] The name of a cue is a field with a menu of usual names. Any other name can be typed.
- [self] Suggest Cues asks before it replaces cues of the person on A to F. G and H stay. Undo brings everything back. One cue can go back by itself.
- [snap] Export stands over the Crate's list. [self] It starts with the open folder, or the whole Crate, not with the selected song.
- [snap] Every row of the Crate has a small waveform with its cues. In a narrow list the Time column makes room, and in a small window a flag marks songs with cues of the person.
- [self] The filter My cues shows songs with a cue the person set, moved or named.
- [unit] The first drop is found in songs that are in full swing long before their biggest jump.
UX:
- Flow: Suggest Cues -> Keep Mine or Replace -> "Suggested cues are back" with Undo
- Surface: a question (it can replace someone's work), a menu in the field, a column in the list
- States: no cues of your own "No Cues of Yours Yet"; a song that is not analysed has a flat line
- Words: "What each pad is for", "Yours", "Use Segue's Suggestion", "My cues", "Export"
- Access: ⌥⌘C, ⌃⌥⌘U for one cue, ⌃⌘Z undoes
Status: done

### S-108 Cues that sit where a DJ would put them
As the user, I download a song and its cues are on the real drop, breakdown and return, without setting them by hand.
Depends: S-104, S-107
Acceptance:
- [unit] A melody with a soft bass that comes in before the kick is not the drop.
- [unit] A song that never changes gets only Start.
- [unit] The learned numbers are complete.
- [manual] On songs left out of the learning, more cues are right than with the rules of S-107: first beat of the bar 84% (79%), drop exactly on a phrase 74% (66%), breakdown 67% (50%), the very first drop 42% (31%).
- [manual] All My Fault has its drops at 0:37 and 1:56, Golden State at 0:24 and 2:17.
- [self] The whole Crate is analysed once more. Cues of the person stay.
Status: done

### S-109 Make a folder without leaving Segue
As the user, I make a new folder for my music where I need it, and it is ready to use at once.
Screens: new-folder, new-folder-taken, new-folder-save, watched-folders-new
Depends: S-060, S-095
Acceptance:
- [self] A new folder is a real one in the main music folder. It is watched, and in the Crate, on Home and in Save to at once.
- [self] A name that is there gives that folder, however it is typed. One that was unticked is watched again, and the words say so first.
- [unit] Names with / or :, hidden names and names that are too long are refused with the reason.
- [snap] Save to, Move To and Change Folder have New Folder… at the end. The folder is used right away.
- [self] In the Crate the field opens in the list. Return makes the folder, Escape makes nothing.
UX:
- Flow: + above the folders, Save to > New Folder…, Watched Folders > New Folder, File > New Folder… -> name -> Return
- Surface: a field in the list; a sheet where there is no list to put it in
- States: "“House” is there already."; "“Practice” is there, but not watched. Press Return to watch it."
- Words: "New Folder…", "Folder name", "Create", "Use Folder"
- Access: ⌥⇧⌘N, Return, Escape
Left out: folders in folders, and renaming or deleting. Finder does that, and Segue follows a rename.
Status: done

### S-110 Move songs to another folder
As the user, I drag songs I already have onto a folder, and the files go there.
Screens: move-songs, moved-songs
Depends: S-109
Acceptance:
- [self] The files move. Notes, cues, playlists, the player and the download go along, and a song that plays goes on.
- [self] A drag on a selected song takes every selected one. A folder shows that it takes them.
- [self] Undo puts them back under their old names, also after the folder got another name.
- [self] A name that is taken gets a number. A song that is there already stays. A song without a file is named.
- [self] A move adds no song twice, and none looks missing.
- [self] The line over the list closes after ten seconds, but not while the pointer is over it. Undo in the File menu stays.
- [manual] rekordbox finds moved songs with Auto Relocate.
UX:
- Flow: drag onto a folder, or right-click > Move to Folder > folder or New Folder…, or File > Move to Folder… -> "Moved 4 songs to House" with Undo
- Surface: a line over the list (nothing to decide), a sheet with the folders for the keyboard
- Words: "Move to Folder", "Move 4 Songs", "Already in rekordbox?"
- Access: ⌥⇧⌘M with the arrow keys, ⌥⇧⌘Z undoes
Status: done

### S-111 Open a playlist while it downloads
As the user, I click a playlist in Downloads to see its songs, also while they come in.
Screens: downloads
Acceptance:
- [self] A click on the arrow, the cover or the name opens or closes it, also while three songs report their progress.
- [self] It stays open when its songs go to another section: between two songs, and when all are finished.
Status: done

### S-112 See the time under the pointer
As the user, I move the pointer over the waves in Hot Cues and read the time there.
Screens: hot-cues-pointer, hot-cues-pointer-close
Acceptance:
- [snap] A thin line and the time follow the pointer, on the whole song and up close. Near the right edge the time stands at the left.
- [unit] Up close the time has tenths: 2:19.4.
- [snap] Nothing shows before the start or after the end of the song.
UX:
- Flow: pointer over a wave -> line and time -> pointer leaves, both go
- Surface: on the wave itself (information, no action)
- Access: VoiceOver reads the time of the song from the clock under the waves
Status: done

### S-113 Get cues on the beat in songs with live drums
As the user, I jump to a cue in an old song with a live drummer and land on the beat.
Acceptance:
- [unit] In a song that slows down, each cue is on the real beat.
- [unit] In a song with a steady beat, every cue stays exactly where it was, also with an off-beat rhythm in one part.
- [manual] Of the 919 cues in the Crate of 1 January 2027, 901 stay the same and 18 move, in 5 songs.
Status: done

### S-114 Keep the folders when the whole Crate goes to rekordbox
As the user, I export the whole Crate once and find each folder as its own playlist in rekordbox.
Screens: export-crate, export-done-crate
Depends: S-106
Acceptance:
- [self] The one file has a playlist for each folder, with the folder's name. Songs outside them are in "Other Songs". Without folders there is one playlist, "Segue".
- [unit] Each song is in the file once, also when two playlists have it. No name comes twice.
- [manual] Import Playlist in rekordbox 7 brings the playlist and the cues (tried on 1 January 2027). When the playlist is there already, rekordbox asks to replace it: OK brings in the new songs (71 became 83, no copies in the list), and only those are analysed. It leaves the songs it knows as they are; Import To Collection on selected songs replaces their cues.
- [snap] The window and the Guide say how to bring in new songs and changed cues, and how to stop rekordbox's own cue on pad G.
UX:
- Flow: Export -> The whole Crate -> Export -> in rekordbox, right-click each playlist -> Import Playlist
- Surface: the same sheet
- Words: "158 songs, with a playlist for each folder"
Status: done

## Later

DJ direction, in the order Jai chose after M6: Learning (glossary and practice exercises), then Sets (order a playlist and export to rekordbox).

- Subtitle download.
- Menu bar item with paste-to-download.
- A command line tool so agents and scripts can queue downloads.
- Audio extras: normalize loudness, cover art, tags.
- iCloud sync of history.

### Maybe: sign in with YouTube

Left out on 26 December 2026. Google's API does not give the personal home feed to other apps, so an account would only add playlists, liked songs and subscriptions. It needs a Google Cloud project made by the user, and a sign-in in the normal browser. Asked for again on 28 December 2026, to add new songs to playlists named like the folders. The user chose the button of S-096 for now. If it comes back, it is optional and lives in Settings.
