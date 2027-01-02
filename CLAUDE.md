# Segue

A native macOS app in SwiftUI. It runs on this Mac only, with a local
SwiftData database and no server.

## Layout

- `Sources/Segue/` the app. `App.swift` has the window, menus, and the database location.
- `Sources/SegueKit/` rules and data logic with no SwiftUI. Tests in `Tests/SegueKitTests/`.
- `Package.swift` a Swift package. There is no Xcode project.
- `build.sh` builds, signs, and installs `~/Applications/Segue.app`.
- `Icon/AppIcon.icon` the app icon, an Icon Composer file (JSON plus SVG layers). `build.sh` compiles it with `tools/make_icon.sh`; `tools/icon_review.sh` renders every look into one PNG.
- `Fonts/` the font for titles, with its license. `build.sh` copies it into the app.
- `site/` the website, one page (`index.html`) and its pictures. `.github/workflows/website.yml` puts it online with each push that changes it. Links that leave the page open in a new tab.
- `docs/images/` the pictures of the README. Album covers are blurred there and on the website: never publish one with real covers.
- `docs/` the brief, the screen index, and the user stories, when they exist.

## Build and check

- Build and install: `./build.sh`. Add `--open` to restart the app with the new build. The build shows warnings; fix them.
- Unit tests: `swift test -c release -Xswiftc -enable-testing --scratch-path ~/Library/Developer/Segue/test-release` (optimized: the audio tests take over a minute without it).
- Self-test (the app's real functions on a /tmp store): `tools/selftest.sh`. Exit 0 when every check passes. Add a check for every story with logic in `SelfTest.swift`.
- After every UI change, take snapshots with sample data and look at them: `tools/snap.sh`.
  It writes `/tmp/Segue-shots/<page>-light.png` and `-dark.png` for every sidebar page, and `settings-<tab>-light.png` and `-dark.png` for every Settings tab, then quits. `APP_SNAPSHOT_PAGES=all,settings tools/snap.sh` limits the pages.
  `APP_SEED=0 APP_SNAPSHOT_PAGES=first-download tools/snap.sh` downloads into an empty list and prints PASS when no row is cut off.
  `APP_SNAPSHOT_PAGES=crate-search tools/snap.sh` searches a Crate of 1,800 songs and prints the longest freeze of each step. Run it after a change to the Crate's table or the Mix Finder.
  `APP_SNAPSHOT_PAGES=home-scroll tools/snap.sh` scrolls Home and clicks Refresh with a Crate of 500 songs, and prints PASS when new shelves do not stop it (a stray long step or two comes from the rest of the Mac). Run it after a change to Home's cards or shelves.
  `APP_SNAPSHOT_SIZE=784x560` shows a small window. `SEGUE_SEED_MUSIC=<folder>` uses real files, for covers and waveforms; never publish those images.
  For a panel, sheet, or popover, add a capture to `Snapshot.swift` like the Settings loop.
- Snapshots, seed data, and the self-test refuse to run without `APP_STORE` in /tmp.
- Never test against the real database in `~/Library/Application Support/Segue/`.
- Then check the grid: `tools/grid-lint.sh` and `swift tools/check-layout.swift /tmp/Segue-shots/*-layout.json`. Both print PASS.
- A change is done when the build has no errors, the grid checks pass, and you looked at the light and dark snapshots.

## Design rules

- The look is sleek and flat, in the colors of the two songs on the decks. The user found the first glass version heavy and too 3D: no gradients, bright rims, shadows, or tilting on parts of a page. The pieces are in `UI/Glass.swift`: `Light` (every tone), `Room` (the light behind every page), `.surface()` (cards), `.gel()` (a flat fill), `.floatingBar()` (bars over a page), `PlayDisc`, `.mainAction()` (the one main button).
- The light is even: no side of the window is bright while another is black. The sidebar is a step quieter than the page.
- Controls on pages and sheets are Segue's own, in `UI/Controls.swift`: `QuietButton` (from `.quietControls()`), `Segments`, `PillPicker`, `MenuName`, `.wellField()`, `CoverDisc`. `Steps`, `Fader`, `QuietSwitch`, `TickBox`. Give every sheet `.sheetLook()`. Ask questions with `.ask()` (`UI/Ask.swift`), never `.alert` or `.confirmationDialog`.
- Never add a system toolbar: in full screen macOS moves it to a gray window of its own. `UI/Shell.swift` has Segue's window: `.topBar { }` on every page, `SearchField`, `SidebarButton`. The app must look the same in full screen: check with `APP_SNAPSHOT_PAGES=full-screen tools/snap.sh` (it takes the whole screen for some seconds).
- The player shows the one song that plays. The two-song view is only for the Practice page (`AppModel.playerShowsPair`).
- Both players, `MonitorBar` and `PreviewBar`, are built from `UI/PlayerBar.swift`: `SongPlayer` puts everything on one center line over the page's width, with all controls but play in the right corner. The user chose that; never a second row, except below 860 pt. A new icon must fit at 784x560. The pair on the Practice page has its own layout.
- The full player: `FullPlayer.swift`. It fills Segue's window and never puts the window in full screen: the user asked for that. The wave behind it is in `UI/FullWave.swift`, in Core Animation layers. Measure it with `APP_SNAPSHOT_PAGES=player-cost tools/snap.sh`. Its cover is the only thing with a shadow.
- Home is the first page (`SidebarItem.home`, called Get Music before S-100). `HomeBar.swift` has the field, the folder chips and the card of a link; `Suggestions.swift` keeps a page of shelves for each folder. A chip also sets the save folder (`suggest(for:)`). Save to must always be in view there: the user missed it once.
- Home must scroll smoothly: the user noticed when it did not. A `SongCard` at rest draws its buttons as pictures and has the real ones only under the pointer, so change both looks together. Shelves are made one by one ahead of the scrolling, not lazily. Covers come from `WebArtwork` (small, decoded off the main thread, kept in memory), never from `AsyncImage`. Refresh shows the loading page at once (`Suggestions.begin`).
- Songs that are here already carry `OwnedMark` in every list of Home (`Owned.swift`). The rules for "the same song" and "another version" are in `OwnedSongs` and `SongName` (SegueKit). The marks and the question before a download use the same rules.
- More Like This has one icon, drawn in `UI/LikeMark.swift`, and one button, `LikeButton`. It is on every song of Home and the Crate. `SongIcon` there is the button behind it and behind `MusicPageButton` (Open in YouTube Music), which is on Home only: the user does not want it in the Crate.
- Open every web link with `AppModel.openLink`, never `openURL` or `NSWorkspace` directly: it uses the browser from Settings (`Browser.swift`).
- What plays next in the Crate is `crateList` (`PlayNext.swift`): the list on screen. A new filter in `CrateView.rows` counts there by itself.
- The Crate's folders are a column (`FolderColumn.swift`) when `hasFolderColumn`, else a menu in the filter bar. Keep both working.
- New folders (`NewFolder.swift`) go through `makeWatchedFolder`, with the rules of `FolderName` (SegueKit). Songs move only through `moveSongs` (`SongMoves.swift`): it changes every place that keeps a path at once, holds the folder check back meanwhile, and remembers the way back for Undo.
- Color means the musical key and nothing else: `UI/KeyColor.swift`, `CamelotColor`. Energy is the height of a bar, in the key's color. In the Crate only the Title column may grow: the user wants full names, and the Hot Cues column at its width of 196.
- Waveforms of one song show the lows, mids and highs in three shades of the key color (`CamelotColor.wave`, split by `BandSplitter`). The highs stand out most: lightest on dark, darkest on light. The decks on the Practice page keep `CamelotColor.deck`, because one color there means one deck.
- What you hear now is always where a wave is brightest, never hidden: after the last letter of the name (`now` in `UI/LiveWordmark.swift`), at both edges of the cover in the Full Player. `UI/SongPulse.swift` puts the bars on the beats and gives the ring around the wheel its push on each kick. The bars never bounce: the user asked for that.
- The wave in the name is faint behind the letters (`strength`). The ring around the wheel keeps one color.
- Titles and big numbers are in Outfit: `.pageTitle`, `.cardTitle`, `.sectionTitle`, `.partTitle` (`UI/Type.swift`). Song names, lists, buttons and all small text stay in the system's font. Never use `.title` styles for words other than song names.
- The name is drawn, not typed: `Wordmark` (`UI/Wordmark.swift`), the jog wheel of the app icon and "segue". Its dot takes the accent. `LiveWordmark` moves it while a song from the Crate plays, never for one that is not downloaded (the user asked for that), in Core Animation layers (a SwiftUI Canvas took ten times the work); measure a change with `APP_SNAPSHOT_PAGES=name-cost tools/snap.sh`. Change the wheel in the icon and there together.
- Hot cues (`HotCue.swift`, `CuePlace.swift` in SegueKit, `HotCues.swift`, `HotCuesView.swift`): change them only through `Track.cues`. A suggestion has an outlined letter, the user's own a filled one, and no analysis may ever change the user's. Pads have fixed jobs (A Start to F Mix out, `CuePlace.Kind`). Only Replace in Suggest Cues and Use Segue's Suggestion may replace a cue of the user, with Undo. The rows of the Crate show the cues on `Track.smallWave` (`CuePreview`), which the analysis makes: no list may read music files. The keys 1 to 8 go through `PadKeys`, never a menu shortcut: a menu would take the digits from every field.
- The two waves over the pads show the time under the pointer (`UI/PointerTime.swift`), up close with tenths. Its snapshots `hot-cues-pointer` and `hot-cues-pointer-close` move the window under the real pointer, so do not touch the mouse meanwhile.
- Which playlists are open in Downloads is in `AppModel.openBatches`, not in the row: the row is made anew when its songs go to another section.
- `BarFinder.swift` and `SongPartsWeights.swift` hold weights learned from rekordbox's beats and phrases. `TrackStructure.lag` belongs to them, and so do the inputs in `SongParts.swift` and `SongSound.swift`: change none by hand, not even their order.
- `SongParts` finds the first beat of the bar, the parts of a song and the cues A to F. Judge a change on songs left out of the learning, and look at how many drops land in the second half of a song (rekordbox: 9%): the scores alone hid that once. Good examples: All My Fault (0:37, 1:56) and Golden State (0:24, 2:17), where the full bass comes in after the melody. A change needs a higher `analysisVersion`.
- `BeatDrift.swift` is the last step for suggested cues: it moves them onto the real beat in songs whose tempo wanders (live drums), and leaves every other song alone. The user's rule: a cue that is right must not move. So before and after any change to the engine, compare all cues of the whole Crate (read its database, run both engines on the files) and look at each one that moved. Version 8 moved 18 of 919.
- The rekordbox export (`Rekordbox.swift`, `RekordboxExport.swift`) writes one XML file and never touches rekordbox's own database. What rekordbox has already must stay in it. The whole Crate gets one playlist per folder (`RekordboxPlaylist.perFolder`), each song once in the file.
- The accent is the key color of the song that plays, or of Deck A on the Practice page ("Song", `ThemeStore.defaultID`). People can pick a fixed one in Settings > Appearance. Light or dark mode is a choice there too (`AppearanceMode`); System follows the Mac.
- `Decks.swift` decides what is on the decks. A view that does heavy work must not read `Palette` in its body: the accent changes with each song. Use `.tint` there.
- The Guide (`GuideView.swift`) explains the app. Its words are in `GuideContent.swift` (SegueKit). When a feature, a button's name or a shortcut changes, change the Guide too: the self-test compares its shortcuts with the menus, but nothing checks the sentences.
- The controller on the Learn page: `DeckPanel` (SegueKit) has the rules, `DeckGuideView.swift` the mouse and keys, `DeckFaces.swift` the drawing. It makes no sound. The self-test uses it with a real mouse. Measure the wheels with `APP_SNAPSHOT_PAGES=deck-cost tools/snap.sh`.
- The player's drawing stays still while a song plays. Only small views read `player.time` (`Clock`, the playheads). Both times stand together at the left (`SongTime`), as the user asked.
- Views use `.tint`, `Palette.accent`, `Palette.accentText` (accent-colored text), and `Palette.onAccent` (text on an accent fill). Never hard-code colors, radii, or durations in views.
- Compare accents: add `APP_ACCENT=<id>` to the snapshot command.
- Spacing comes from `Space` in `UI/Grid.swift`, on a 4 pt grid. Mark custom pages and cards with `.gridArea` and `.gridProbe`.
- Windows open calm: `.noInitialFocus()` on every window and sheet (no focus ring or selected text on open), `.fitsContent()` on sheets and Settings tabs (no scroll bar with nothing to scroll). System scroll bars. Both in `UI/WindowBehavior.swift`.
- Settings: one tab per topic in `SettingsView.swift`, one grouped Form per tab. Add a case to `SettingsTab` for a new tab.
- Every folder or file path Segue keeps must follow a rename in Finder: add new ones to `use` and `rememberFolders` in `FolderTrail.swift`. Call `followFolders()` before making a folder.
- What stays Apple's: the menu bar, the menus that open, file panels, and the three round window buttons. Never use `.bordered`, `.borderedProminent`, `.roundedBorder`, or a segmented picker: the accent makes their text colored and hard to read.
- Colors: `.primary`, `.secondary`, `.tint`, and system colors. Never fixed grays or white for text.
- Every action has a menu bar item and a keyboard shortcut.
- `Label` for icon and text pairs. SF Symbols for icons.
- `ContentUnavailableView` for empty states.
- No Liquid Glass (`glassEffect`): the user found the see-through player hard to use. The bars at the bottom are solid (`StudioStyle.bar`).

## Skills

The bama plugin has a skill for each step: `mac-design` (design rules),
`design-system` (accent and tokens), `layout-grid`, `ux-design`,
`swift-swiftui`, `os-integrations`, `performance`, `build-and-verify`,
`test-mac-app`, `app-icon`, `user-stories`, and `improve-loop`. Use them.

## Git

- Commit after each working change, with a message that says what the user can now do.
