import SwiftUI
import Observation

/// Launch arguments for headless screenshots: `--topic <id>` puts a topic first, `--card <n>` opens card n (1-based) of it, `--index` opens the Index sheet.
enum Launch {
    private static func value(_ flag: String) -> String? {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: flag), i + 1 < a.count else { return nil }
        return a[i + 1]
    }
    static var topic: String? { value("--topic") }
    static var card: Int? { value("--card").flatMap(Int.init).map { max(0, $0 - 1) } }
    static var showIndex: Bool { ProcessInfo.processInfo.arguments.contains("--index") }
    /// `--profile` opens the profile screen.
    static var showProfile: Bool { ProcessInfo.processInfo.arguments.contains("--profile") }
    /// `--preview` shows a topic without a narration as its picture alone, laid out like the Narrated screen (see PicturePreview).
    static var preview: Bool { ProcessInfo.processInfo.arguments.contains("--preview") }
    /// `--seek 12.5` opens the first topic paused at that second of its narration (for frame grabs: tools/scene/scene.py sheet).
    /// `--hide labels` / `--hide all`: draw a scene without its words (labels and text) or without anything, so `scene.py lint` can diff the frames.
    static var hide: String? { value("--hide") }
    static var seek: Double? { value("--seek").flatMap(Double.init) }
}

/// Per-launch state shared by all pictures: once the reader has touched any picture, the cue pill stays away.
@Observable final class Session { var learned = false }

@Observable final class Store {
    let topics: [Topic]

    init(history: History) {
        // Every Topics/<id>.json in the bundle that has a narration is a topic in the feed (owner, 2026-11-03: Narrated only).
        // Topics without one stay in the bundle, hidden, until they are narrated.
        let urls = Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: "Topics") ?? []
        var all = urls.map { try! JSONDecoder().decode(Topic.self, from: Data(contentsOf: $0)) }
            .filter { Narration.load($0.id) != nil || $0.id == Launch.topic }   // `--topic <id>` previews a topic that has no narration yet, as Cards
        all = Self.unseenFirst(all, history)
        if let first = Launch.topic, let i = all.firstIndex(where: { $0.id == first }) { all.insert(all.remove(at: i), at: 0) }
        topics = all
    }

    /// The feed's order, set once per launch: topics never started, then ones started but left early, both shuffled, then watched ones, longest ago first.
    private static func unseenFirst(_ all: [Topic], _ history: History) -> [Topic] {
        let rest = all.filter { history.watched[$0.id] == nil }.shuffled()
        let done = all.filter { history.watched[$0.id] != nil }.sorted { history.watched[$0.id]! < history.watched[$1.id]! }
        return rest.filter { !history.started.contains($0.id) } + rest.filter { history.started.contains($0.id) } + done
    }

    func topic(_ id: String) -> Topic? { topics.first { $0.id == id } }

    /// Links for a `more` card: the listed topics that exist, else up to 3 others (same theme first).
    func related(to t: Topic, links: [String]) -> [Topic] {
        let listed = links.compactMap(topic).filter { $0.id != t.id }
        if !listed.isEmpty { return listed }
        let rest = topics.filter { $0.id != t.id }
        return Array((rest.filter { $0.theme == t.theme } + rest.filter { $0.theme != t.theme }).prefix(3))
    }
}
