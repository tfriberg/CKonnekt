import Foundation

/// How long ago something happened, in the words the app uses.
enum RelativeTime {
    /// "just now", "2 minutes ago", "3 days ago".
    ///
    /// The times are rounded down, so "59 minutes ago" becomes "59 minutes
    /// ago" and "60 minutes ago" becomes "1 hour ago".
    static func describe(_ date: Date?, now: Date = .now) -> String {
        guard let date else { return "never" }
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "just now" }

        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes) minute\(minutes == 1 ? "" : "s") ago" }

        let hours = Int(minutes / 60)
        if hours < 24 { return "\(hours) hour\(hours == 1 ? "" : "s") ago" }

        let days = Int(hours / 24)
        if days < 7 { return "\(days) day\(days == 1 ? "" : "s") ago" }

        let weeks = Int(days / 7)
        if weeks < 5 { return "\(weeks) week\(weeks == 1 ? "" : "s") ago" }

        let months = Int(days / 30)
        return "\(months) month\(months == 1 ? "" : "s") ago"
    }
}
