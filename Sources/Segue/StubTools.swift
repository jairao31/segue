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
      if [ "$a" = "--flat-playlist" ]; then
        echo '{"title":"Stub Playlist","uploader":"Stub Channel","entries":[{"id":"stubitem1","title":"Stub One","url":"https://www.youtube.com/watch?v=stubitem1","duration":61},{"id":"stubitem2","title":"Stub Two","url":"https://www.youtube.com/watch?v=stubitem2","duration":62},{"id":"stubitem3","title":"Stub Three","url":"https://www.youtube.com/watch?v=stubitem3","duration":63},{"id":"stubitem4","title":"[Private video]"}]}'
        exit 0
      fi
    done
    for a in "$@"; do
      if [ "$a" = "--dump-single-json" ]; then
        if [ "$SEGUE_STUB" = "unsupported" ]; then echo "ERROR: Unsupported URL: x" >&2; exit 1; fi
        echo '{"title":"Stub Video","thumbnail":null,"duration":61,"uploader":"Stub Channel"}'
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
    [ -n "$SEGUE_STUB_ARGS" ] && echo "$@" >> "$SEGUE_STUB_ARGS"
    home=""; tmp=""; audio=""; name="Stub Video"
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
    ext="mp4"; [ -n "$audio" ] && ext="$audio"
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
