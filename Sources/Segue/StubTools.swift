import Foundation

/// Fake yt-dlp, ffmpeg, and ffprobe for tests and snapshots.
/// They never touch the network and only work on a /tmp store:
///   SEGUE_STUB_TOOLS=1 SEGUE_TOOLS_DIR=/tmp/Segue-stub-tools APP_STORE=/tmp/x.store Segue
/// The fake yt-dlp follows the real one's arguments and output marks.
/// SEGUE_STUB=private makes a download fail. SEGUE_STUB_FAIL=stubitem2 fails just that playlist item.
///  SEGUE_STUB_DELAY sets the pause between progress lines.
enum StubTools {
    static var requested: Bool {
        ProcessInfo.processInfo.environment["SEGUE_STUB_TOOLS"] == "1" && Store.isOverridden
    }

    static func installIfRequested(into directory: URL) {
        guard requested else { return }
        install(into: directory)
    }

    static func install(into directory: URL) {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        write(ytDlp, named: "yt-dlp", in: directory)
        write("#!/bin/bash\necho \"stub converter\"\n", named: "ffmpeg", in: directory)
        write(ffprobe, named: "ffprobe", in: directory)
    }

    private static func write(_ script: String, named name: String, in directory: URL) {
        let url = directory.appending(path: name)
        try? script.write(to: url, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    /// Reads "Artist - Title [Em 126].mp3" and answers like the real probe tool, with a key and tempo tag.
    private static let ffprobe = #"""
    #!/bin/bash
    for a in "$@"; do
      if [ "$a" = "-show_format" ]; then
        path="${@: -1}"
        base="$(basename "$path")"; name="${base%.*}"
        if [[ "$name" =~ ^(.*)\ -\ (.*)\ \[([^\ ]+)\ ([0-9.]+)\]$ ]]; then
          printf '{"format":{"duration":"200.0","tags":{"title":"%s","artist":"%s","genre":"House","TBPM":"%s","TKEY":"%s"}}}\n' \
            "${BASH_REMATCH[2]}" "${BASH_REMATCH[1]}" "${BASH_REMATCH[4]}" "${BASH_REMATCH[3]}"
        else
          printf '{"format":{"duration":"60.0","tags":{}}}\n'
        fi
        exit 0
      fi
    done
    echo "stub probe"
    """#

    private static let ytDlp = #"""
    #!/bin/bash
    # Stand-in for yt-dlp. Never touches the network.
    if [ "$1" = "--version" ]; then echo "${SEGUE_STUB_VERSION:-2026.01.01}"; exit 0; fi
    for a in "$@"; do
      case "$a" in ytsearch*)
        query="${a#*:}"
        if [ "$query" = "Nobody Missing Song" ]; then echo '{"title":"x","entries":[{"id":"stubother1","title":"Something else","duration":200}]}'; exit 0; fi
        printf '{"title":"search","entries":[{"id":"stubcover1","title":"%s karaoke cover","duration":200},{"id":"stub%s","title":"%s","duration":215,"channel":"Stub"}]}\n' \
          "$query" "$(echo "$query" | tr -dc 'A-Za-z0-9' | cut -c1-20)" "$query"
        exit 0;;
      esac
    done
    for a in "$@"; do
      case "$a" in *"%(url)s"*)
        if [ -z "$SEGUE_STUB_STREAM" ]; then echo "ERROR: [youtube] abc: Private video. Sign in if you've been granted access" >&2; exit 1; fi
        printf '2\t%s\n' "$SEGUE_STUB_STREAM"; exit 0;;
      esac
    done
    case "${@: -1}" in https://music.youtube.com/search*)
      if [[ "${@: -1}" == *nothing* ]]; then echo '{"title":"x","entries":[]}'; exit 0; fi
      echo '{"title":"x - songs","entries":[{"id":"stubfound1","title":"Found One","url":"https://music.youtube.com/watch?v=stubfound1"},{"id":"stubfound2","title":"Found Two","url":"https://music.youtube.com/watch?v=stubfound2"}]}'
      exit 0;;
    esac
    for a in "$@"; do
      if [ "$a" = "--flat-playlist" ]; then
        echo '{"title":"Stub Playlist","uploader":"Stub Channel","entries":[{"id":"stubitem1","title":"Stub One","url":"https://www.youtube.com/watch?v=stubitem1","duration":61},{"id":"stubitem2","title":"Stub Two","url":"https://www.youtube.com/watch?v=stubitem2","duration":62},{"id":"stubitem3","title":"Stub Three","url":"https://www.youtube.com/watch?v=stubitem3","duration":63},{"id":"stubitem4","title":"[Private video]"}]}'
        exit 0
      fi
    done
    for a in "$@"; do
      if [ "$a" = "--dump-single-json" ]; then
        case "${@: -1}" in *v=stubset01*)
          echo '{"title":"Stub Set at the Lake","thumbnail":null,"duration":3600,"uploader":"Stub DJ","description":"Recorded live.\n\n00:00 Nova Lane - Midnight Drive [Night Label]\n04:10 ID - ID\n09:30 Pier 9 - Low Tide (Extended Mix)\n1:02:05 Nobody - Missing Song\nFollow: https://example.com"}'
          exit 0;;
        esac
        if [ "$SEGUE_STUB" = "unsupported" ]; then echo "ERROR: Unsupported URL: x" >&2; exit 1; fi
        echo '{"title":"Stub Song","thumbnail":null,"duration":61,"uploader":"Stub Channel"}'
        exit 0
      fi
    done
    if [ "$SEGUE_STUB" = "sitechange" ]; then
      echo "ERROR: [youtube] abc: Unable to extract player response; please report this issue" >&2
      exit 1
    fi
    if [ "$SEGUE_STUB" = "private" ]; then
      echo "ERROR: [youtube] abc: Private video. Sign in if you've been granted access" >&2
      exit 1
    fi
    # Refuses as many times as the file has lines, one line a time.
    if [ -n "$SEGUE_STUB_REFUSE" ] && [ -s "$SEGUE_STUB_REFUSE" ]; then
      sed -i '' 1d "$SEGUE_STUB_REFUSE"
      printf 'GRAB\t20\t100\tNA\t1000000\t4\n'
      echo "ERROR: unable to download video data: HTTP Error 403: Forbidden" >&2; exit 1
    fi
    [ -n "$SEGUE_STUB_ARGS" ] && echo "$@" >> "$SEGUE_STUB_ARGS"
    home=""; tmp=""; audio=""; name="Stub Song"
    for a in "$@"; do
      case "$a" in
        *v=stubitem*) id="${a##*v=}"; name="Stub $id"
          if [ -n "$SEGUE_STUB_FAIL" ] && [ "$SEGUE_STUB_FAIL" = "$id" ]; then
            echo "ERROR: [youtube] $id: Video unavailable" >&2; exit 1
          fi;;
      esac
    done
    while [ $# -gt 0 ]; do
      case "$1" in
        -P) case "$2" in home:*) home="${2#home:}";; temp:*) tmp="${2#temp:}";; esac; shift;;
        --audio-format) audio="$2"; shift;;
      esac
      shift
    done
    ext="${audio:-mp3}"
    mkdir -p "$home" "$tmp"
    printf 'partial' > "$tmp/$name.$ext.part"
    delay="${SEGUE_STUB_DELAY:-0.05}"
    for i in 1 2 3 4 5; do
      printf 'GRAB\t%d\t100\tNA\t1000000\t%d\n' $((i*20)) $((5-i))
      sleep "$delay"
    done
    [ -n "$audio" ] && echo "[ExtractAudio] Destination: $name.$ext"
    out="$home/$name.$ext"
    mv "$tmp/$name.$ext.part" "$out"
    printf 'GRABFILE\t%s\n' "$out"
    """#
}
