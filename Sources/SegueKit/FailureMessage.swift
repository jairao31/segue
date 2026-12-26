import Foundation

/// Turns the downloader's error text into a short sentence for the person.
public enum FailureMessage {
    public static let generic = "Download failed. Retry, or update the Downloader."

    public static func from(_ errorText: String) -> String {
        let text = errorText.lowercased()
        func has(_ needles: String...) -> Bool { needles.contains { text.contains($0) } }

        if has("private video") { return "This song is private." }
        if has("video unavailable", "this video is not available", "has been removed", "no longer available", "is unavailable") {
            return "This song is unavailable."
        }
        if has("sign in to confirm", "confirm your age", "age-restricted", "login required", "members-only") {
            return "This song needs a sign-in, which Segue doesn't support."
        }
        if has("unsupported url") { return "This link isn't supported." }
        if has("http error 429", "too many requests") { return "Too many requests. Try again later." }
        if has("network is unreachable", "temporary failure in name resolution", "nodename nor servname",
               "unable to download webpage", "timed out", "connection reset", "no address associated",
               "internet connection appears to be offline") {
            return "No internet connection."
        }
        if has("ffmpeg not found", "ffprobe not found", "ffmpeg is not installed", "avconv and ffmpeg not found") {
            return "The Converter is missing. Reopen Segue to get it again."
        }
        if Refusal.isRefused(errorText) { return "YouTube refused this download. Try again in a few minutes." }
        if has("no space left") { return "The disk is full." }
        if has("permission denied") { return "Segue can't write to the Save folder." }
        return generic
    }
}
