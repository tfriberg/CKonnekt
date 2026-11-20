import Foundation
import Testing

@testable import OsxConnectKit

@Suite("Alert actions")
struct AlertActionsTests {
    /// A notification carries a few buttons, so only some of the actions
    /// the phone offers fit on it.
    @Test("Only the actions that fit are shown")
    func onlyWhatFitsIsShown() {
        let titles = ["Reply", "Mark as Read", "Mute", "Archive"]
        #expect(AlertActions.shown(titles) == ["Reply", "Mark as Read", "Mute"])
        #expect(AlertActions.overflow(titles) == ["Archive"])
    }

    /// The actions that do not fit are written into the body, so the user
    /// still sees what the phone can do.
    @Test("The actions that do not fit go into the body")
    func theRestGoIntoTheBody() {
        let titles = ["Reply", "Mark as Read", "Mute", "Archive"]
        #expect(
            AlertActions.body(text: "Bring the good bread", titles: titles)
                == "Bring the good bread\nArchive"
        )
    }

    /// An alert with no body of its own shows only the actions.
    @Test("An alert without a body shows only the actions")
    func anAlertWithoutABody() {
        let titles = ["Reply", "Mark as Read", "Mute", "Archive"]
        #expect(AlertActions.body(text: "", titles: titles) == "Archive")
    }

    /// An alert with few enough actions keeps its body as it was.
    @Test("An alert that fits keeps its body")
    func anAlertThatFits() {
        let titles = ["Reply", "Mark as Read"]
        #expect(AlertActions.body(text: "Bring the good bread", titles: titles) == "Bring the good bread")
        #expect(AlertActions.overflow(titles).isEmpty)
    }
}
