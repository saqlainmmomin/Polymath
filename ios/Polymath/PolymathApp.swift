import SwiftUI

@main
struct PolymathApp: App {
    @State private var store: Store
    @State private var history: History
    @State private var session = Session()
    @State private var profile = Profile()
    @State private var shelf = Shelf()

    init() {
        let h = History()   // read first: the feed's order depends on it
        _history = State(initialValue: h)
        _store = State(initialValue: Store(history: h))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if profile.onboarded { FeedView() } else { OnboardingView() }
            }
            .environment(store)
            .environment(session)
            .environment(profile)
            .environment(shelf)
            .environment(history)
        }
    }
}
