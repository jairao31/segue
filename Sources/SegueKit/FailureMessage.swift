import Foundation

/// Turns the downloader's error text into a short sentence for the person.
public enum FailureMessage {
    public static let generic = "Download failed. Retry, or update the Downloader."

    public static func from(_ errorText: String) -> String {
        let text = errorText.lowercased()
        func has(_ needles: String...) -> Bool { needles.contains { text.contains($0) } }

        if has("cookie database", "cookies database", "failed to load cookies", "failed to decrypt cookie", "could not copy chrome cookie", "could not copy brave cookie") {
            return "Can’t read the browser session. Open the selected browser, sign in to YouTube and allow access if macOS asks. Select the browser again to retry."
        }
        if has("not a bot", "confirm you’re human") {
            return "YouTube needs verification. Select your signed-in browser in the YouTube menu above. If already selected, check YouTube in that browser and retry."
        }
        if has("private video") { return "This video is private." }
        if has("video unavailable", "this video is not available", "has been removed", "no longer available", "is unavailable") {
            return "This video is unavailable."
        }
        if has("sign in to confirm", "confirm your age", "age-restricted", "login required", "members-only") {
            return "Sign-in required. For YouTube, select a browser with access in Downloads."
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
        if has("no space left") { return "The disk is full." }
        if has("permission denied") { return "Segue can't write to the Save folder." }
        return generic
    }
}
