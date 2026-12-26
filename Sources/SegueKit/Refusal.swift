import Foundation

/// YouTube refuses some of the addresses it hands out, whatever the song. A new address usually works.
public enum Refusal {
    /// How often to ask for a new address before giving up.
    public static let retries = 5

    public static func isRefused(_ errorText: String) -> Bool {
        let text = errorText.lowercased()
        return text.contains("http error 403") || text.contains("403: forbidden")
    }

    /// The last tries take the stream that is cut into parts. It is refused far less, and sounds a little less good.
    public static func usesParts(attempt: Int) -> Bool { attempt >= retries - 1 }
}
