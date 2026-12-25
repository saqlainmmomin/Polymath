import SwiftUI

/// Opened from the avatar: who you are, the topics you saved and watched as picture cards, then every topic to explore.
/// No counts, scores or streaks (PRODUCT.md).
struct ProfileView: View {
    @Environment(Store.self) private var store
    @Environment(Profile.self) private var profile
    @Environment(Shelf.self) private var shelf
    @Environment(History.self) private var history
    let pick: (String) -> Void
    @State private var filter = Filter.all
    @State private var editing = false

    private enum Filter: Hashable { case all, unwatched, theme(String) }

    var body: some View {
        // By id, not the feed's shuffled order, so a topic stays where you last found it.
        let topics = store.topics.sorted { $0.id < $1.id }
        let saved = topics.filter { shelf.saved.contains($0.id) }
        let watched = topics.filter { history.watched[$0.id] != nil }.sorted { history.watched[$0.id]! > history.watched[$1.id]! }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                if !profile.interests.isEmpty { interests }

                heading("Saved")
                if saved.isEmpty {
                    Text("Tap the bookmark on a topic to keep it here.").font(S.rounded(16)).foregroundStyle(S.text2).padding(.horizontal, 21)
                } else {
                    row(saved)
                }

                if !watched.isEmpty {
                    heading("Watched lately")
                    row(Array(watched.prefix(10)))
                }

                heading("Explore")
                filters(topics, someWatched: !watched.isEmpty && watched.count < topics.count)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .top), GridItem(.flexible(), spacing: 12, alignment: .top)], spacing: 20) {
                    ForEach(topics.filter(shown)) { card($0, note: true) }
                }
                .padding(.horizontal, 21).padding(.top, 16)
            }
            .padding(.top, 32).padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Color(light: 0xFFFFFF, dark: 0x09090B).ignoresSafeArea())
        .sheet(isPresented: $editing) { EditProfileView() }
    }

    // MARK: who you are

    private var header: some View {
        HStack(spacing: 14) {
            Text(profile.name.first.map { String($0).uppercased() } ?? "?")
                .font(S.rounded(24, .semibold)).foregroundStyle(S.text)
                .frame(width: 56, height: 56).background(Circle().fill(S.line))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name.isEmpty ? "You" : profile.name).font(S.rounded(22, .medium)).foregroundStyle(S.text)
                Text("Kept on this phone").font(S.rounded(14)).foregroundStyle(S.text2)
            }
            Spacer(minLength: 8)
            Button { editing = true } label: {
                Text("Edit").font(S.rounded(16, .medium)).foregroundStyle(S.text)
                    .padding(.horizontal, 16).frame(height: 44).background(Capsule().fill(S.line))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit name and interests")
        }
        .padding(.horizontal, 21)
    }

    private var interests: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Subject.all.filter { profile.interests.contains($0.name) }, id: \.name) { s in
                    HStack(spacing: 6) {
                        Image(systemName: s.icon).font(.system(size: 13, weight: .medium)).foregroundStyle(s.color)
                        Text(s.name).font(S.rounded(14, .medium)).foregroundStyle(S.text)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Capsule().fill(s.color.opacity(0.14)))
                }
            }
            .padding(.horizontal, 21)
        }
        .scrollIndicators(.hidden)
        .padding(.top, 16)
    }

    // MARK: topics

    private func heading(_ t: String) -> some View {
        Text(t).font(S.rounded(20, .semibold)).foregroundStyle(S.text).padding(.horizontal, 21).padding(.top, 28).padding(.bottom, 12)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ topics: [Topic]) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(topics) { card($0, note: false).frame(width: 150) }
            }
            .padding(.horizontal, 21)
        }
        .scrollIndicators(.hidden)
        .frame(height: 206)   // picture and three lines of title: a lazy row can't measure cards it hasn't made yet
    }

    /// `note`: say under the title that it's watched or liked. The rows above say it already.
    private func card(_ t: Topic, note: Bool) -> some View {
        let watched = history.watched[t.id] != nil, liked = shelf.liked.contains(t.id)
        return Button { pick(t.id) } label: {
            VStack(alignment: .leading, spacing: 0) {
                TopicThumb(topic: t)
                Text(t.title).font(S.rounded(15, .medium)).foregroundStyle(S.text)
                    .multilineTextAlignment(.leading).lineLimit(note ? 4 : 3)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                if note, watched || liked {
                    HStack(spacing: 5) {
                        if liked { Image(systemName: "heart.fill").font(.system(size: 11)).foregroundStyle(Color(hex: 0xF43F5E)) }
                        if watched { Text("Watched").font(S.rounded(13)).foregroundStyle(S.text2) }
                    }
                    .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(TapOnly())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(t.title)
        .accessibilityValue([watched ? "Watched" : nil, liked ? "Liked" : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAction { pick(t.id) }
    }

    // MARK: filters

    private func shown(_ t: Topic) -> Bool {
        switch filter {
        case .all: true
        case .unwatched: history.watched[t.id] == nil
        case .theme(let name): t.theme == name
        }
    }

    /// All, the ones not watched yet, then the subjects, fullest first.
    private func filters(_ topics: [Topic], someWatched: Bool) -> some View {
        let sizes = Dictionary(grouping: topics, by: \.theme).mapValues(\.count)
        let themes = sizes.keys.sorted { (sizes[$1]!, $0) < (sizes[$0]!, $1) }
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip("All", .all)
                if someWatched { chip("Not watched yet", .unwatched) }
                ForEach(themes, id: \.self) { chip($0.capitalized, .theme($0)) }
            }
            .padding(.horizontal, 21)
        }
        .scrollIndicators(.hidden)
    }

    private func chip(_ name: String, _ f: Filter) -> some View {
        let on = filter == f
        return Button { filter = f } label: {
            Text(name).font(S.rounded(15, .medium)).foregroundStyle(on ? Color(light: 0xFFFFFF, dark: 0x09090B) : S.text)
                .padding(.horizontal, 14).frame(height: 36).background(Capsule().fill(on ? S.text : S.line))
                .frame(height: 44).contentShape(Rectangle())
        }
        .buttonStyle(TapOnly())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A topic's first picture, still, as it looks at the end of its first beat, on the topic's own backdrop.
struct TopicThumb: View {
    let topic: Topic

    var body: some View {
        Color.clear
            .aspectRatio(1.1, contentMode: .fit)
            .overlay {
                ZStack {
                    topic.look.backdrop
                    if let n = Narration.load(topic.id)?.0 {
                        Pictures.view(topic: topic, index: 0, active: false)
                            .environment(\.pictureClock, n.pictureClock(beat: 0, at: (n.beats.count > 1 ? n.beats[1] : n.duration) - 0.1))
                            .environment(\.stage, topic.look.stage)
                            .padding(.horizontal, 6).padding(.vertical, -14)   // drawn taller than the card, so a glow above the picture runs to the card's edge instead of stopping short
                    }
                }
                .environment(\.colorScheme, topic.look.scheme)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(S.line, lineWidth: 1) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Change the name and interests given at first launch.
struct EditProfileView: View {
    @Environment(Profile.self) private var profile
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var picked: Set<String> = []
    private var ready: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && !picked.isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    label("Name")
                    TextField("Your first name", text: $name)
                        .font(S.rounded(18)).foregroundStyle(S.text)
                        .textContentType(.givenName).textInputAutocapitalization(.words).autocorrectionDisabled().submitLabel(.done)
                        .padding(.horizontal, 16).frame(height: 52)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(S.line))
                    label("Interests, up to \(SubjectGrid.maximum)")
                    SubjectGrid(picked: $picked)
                }
                .padding(.horizontal, 21).padding(.bottom, 24)
            }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.immediately)
            .background(Color(light: 0xFFFFFF, dark: 0x09090B).ignoresSafeArea())
            .navigationTitle("Edit profile").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { profile.finish(name: name, interests: picked); dismiss() }.disabled(!ready)
                }
            }
            .tint(S.text)
        }
        .onAppear { name = profile.name; picked = profile.interests }
    }

    private func label(_ t: String) -> some View {
        Text(t).font(S.rounded(15, .medium)).foregroundStyle(S.text2).padding(.top, 24).padding(.bottom, 10)
    }
}
