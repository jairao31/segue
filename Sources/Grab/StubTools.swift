import Foundation

/// Fake yt-dlp, ffmpeg, and ffprobe for tests and snapshots.
/// They never touch the network and only work on a /tmp store:
///   GRAB_STUB_TOOLS=1 GRAB_TOOLS_DIR=/tmp/Grab-stub-tools APP_STORE=/tmp/x.store Grab
/// The fake yt-dlp follows the real one's arguments and output marks.
/// GRAB_STUB=private makes a download fail. GRAB_STUB_DELAY sets the pause between progress lines.
enum StubTools {
    static var requested: Bool {
        ProcessInfo.processInfo.environment["GRAB_STUB_TOOLS"] == "1" && Store.isOverridden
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
        write("#!/bin/bash\necho \"stub probe\"\n", named: "ffprobe", in: directory)
    }

    private static func write(_ script: String, named name: String, in directory: URL) {
        let url = directory.appending(path: name)
        try? script.write(to: url, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private static let ytDlp = #"""
    #!/bin/bash
    # Stand-in for yt-dlp. Never touches the network.
    for a in "$@"; do
      if [ "$a" = "--dump-single-json" ]; then
        if [ "$GRAB_STUB" = "unsupported" ]; then echo "ERROR: Unsupported URL: x" >&2; exit 1; fi
        echo '{"title":"Stub Video","thumbnail":null,"duration":61,"uploader":"Stub Channel"}'
        exit 0
      fi
    done
    if [ "$GRAB_STUB" = "private" ]; then
      echo "ERROR: [youtube] abc: Private video. Sign in if you've been granted access" >&2
      exit 1
    fi
    home=""; tmp=""; audio=""
    while [ $# -gt 0 ]; do
      case "$1" in
        -P) case "$2" in home:*) home="${2#home:}";; temp:*) tmp="${2#temp:}";; esac; shift;;
        --audio-format) audio="$2"; shift;;
      esac
      shift
    done
    ext="mp4"; [ -n "$audio" ] && ext="$audio"
    mkdir -p "$home" "$tmp"
    printf 'partial' > "$tmp/Stub Video.$ext.part"
    delay="${GRAB_STUB_DELAY:-0.05}"
    for i in 1 2 3 4 5; do
      printf 'GRAB\t%d\t100\tNA\t1000000\t%d\n' $((i*20)) $((5-i))
      sleep "$delay"
    done
    [ -n "$audio" ] && echo "[ExtractAudio] Destination: Stub Video.$ext"
    out="$home/Stub Video.$ext"
    mv "$tmp/Stub Video.$ext.part" "$out"
    printf 'GRABFILE\t%s\n' "$out"
    """#
}
