/// The rules for how the phone's actions fit on one notification.
///
/// A notification carries a few buttons, so only some of the actions the
/// phone offers fit. The ones that do not fit are written into the body of
/// the notification, so the user still sees what the phone can do.
public enum AlertActions {
    /// How many of the phone's actions one notification carries.
    public static let limit = 3

    /// The actions that fit on the notification, in order.
    public static func shown(_ titles: [String]) -> [String] {
        Array(titles.prefix(limit))
    }

    /// The actions that do not fit, in order.
    public static func overflow(_ titles: [String]) -> [String] {
        Array(titles.dropFirst(limit))
    }

    /// The body of the notification.
    ///
    /// The body of the alert comes first, and the actions that did not fit
    /// follow it.
    public static func body(text: String, titles: [String]) -> String {
        let extra = overflow(titles)
        guard extra.isEmpty == false else { return text }

        let actions = extra.joined(separator: ", ")
        if text.isEmpty {
            return actions
        }
        return text + "\n" + actions
    }
}
