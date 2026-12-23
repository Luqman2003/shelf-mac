import SwiftUI

/// Rate and review: the stars and what you thought, kept with the
/// book, or with a whole series, which is rated as one thing.
struct ReviewEditor: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    enum Subject {
        case book(Work)
        case series(key: String, title: ProfileTitle)
    }

    let subject: Subject

    init(work: Work) {
        subject = .book(work)
    }

    /// A title on the Profile: a book, or a series taken as one.
    init(title: ProfileTitle) {
        if case let .series(key) = title.kind {
            subject = .series(key: key, title: title)
        } else {
            subject = .book(title.artwork)
        }
    }

    @State private var stars = 0
    @State private var text = ""

    private var name: String {
        switch subject {
        case let .book(work): work.title
        case let .series(_, title): title.name
        }
    }

    private var author: String? {
        switch subject {
        case let .book(work): work.author
        case let .series(_, title): title.author
        }
    }

    private var cover: some View {
        switch subject {
        case let .book(work):
            CoverTile(title: work.title, kindLabel: work.kind.label, author: work.author, artworkURL: work.displayCoverURL, seed: coverSeed(work.title))
        case let .series(_, title):
            CoverTile(title: title.name, kindLabel: "Series", author: title.author, artworkURL: title.artwork.displayCoverURL, seed: coverSeed(title.name))
        }
    }

    private func save() {
        let rating = stars > 0 ? Double(stars) : nil
        switch subject {
        case let .book(work): store.setReview(text, rating: rating, for: work.id)
        case let .series(key, _): store.setSeriesReview(text, rating: rating, forSeries: key)
        }
    }

    var body: some View {
        ReviewPage(title: name, author: author, stars: $stars, text: $text) {
            cover
        } save: {
            save()
            dismiss()
        }
        .onAppear(perform: load)
    }

    private func load() {
        switch subject {
        case let .book(work):
            let current = store.work(id: work.id) ?? work
            stars = Int((current.rating ?? 0).rounded())
            text = current.review ?? ""
        case let .series(key, _):
            stars = Int((store.seriesRatings[key] ?? 0).rounded())
            text = store.seriesReviews[key] ?? ""
        }
    }
}

/// The page a review is written on: the book, its stars, and as many words
/// as you like.
struct ReviewPage<Cover: View, Sharing: View>: View {
    /// Over the title: the group a review is for.
    var eyebrow: String?
    let title: String
    let author: String?
    @Binding var stars: Int
    @Binding var text: String
    /// Whether it can only be saved with stars.
    var needsStars = false
    var isSaving = false
    var problem: String?
    @ViewBuilder let cover: Cover
    /// At the foot, across from the count of words: who sees them.
    @ViewBuilder let sharing: Sharing
    let save: () -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isWriting: Bool

    private var wordCount: Int {
        text.split(whereSeparator: \.isWhitespace).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                HeaderPill("Cancel") { dismiss() }
                Spacer()
                Button(isSaving ? "Saving…" : "Save", action: save)
                    .buttonStyle(.shelf(.primary, fullWidth: false, height: 36))
                    .disabled(isSaving || (needsStars && stars == 0))
                    .keyboardShortcut(.return)
                    .help("Save (⌘Return)")
            }
            book
            StarPicker(stars: $stars, hint: needsStars ? "Choose a star" : nil) { isWriting = true }
            if let problem { Notice(text: problem) }
            Hairline()
            TextField("Review", text: $text, prompt: .prompt("What did you think?"), axis: .vertical)
                .font(Token.sans(16, 400))
                .lineSpacing(16 * 0.7 - 4)
                .foregroundStyle(Token.text)
                .focused($isWriting)
                .frame(maxHeight: .infinity, alignment: .top)
                .contentShape(Rectangle())
                .onTapGesture { isWriting = true }
            HStack(spacing: 12) {
                Text(wordCount == 1 ? "1 word" : "\(wordCount) words")
                    .textStyle(.subhead)
                    .foregroundStyle(Token.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                sharing
            }
            .padding(.top, 12)
            .overlay(alignment: .top) { Hairline() }
        }
        .frame(maxWidth: Token.Width.flow)
        .padding(.horizontal, Token.pageGutter)
        .padding(.vertical, Token.Space.md)
        .frame(maxWidth: .infinity)
        .background(Token.background)
        .menuCommand(.back) { dismiss() }
        .menuLayer()
        // Esc would close it, and what is written with it.
        .interactiveDismissDisabled()
    }

    private var book: some View {
        HStack(spacing: 16) {
            cover
                .frame(width: 48, height: 72)
            VStack(alignment: .leading, spacing: 4) {
                if let eyebrow { SectionLabel(eyebrow) }
                Text(title)
                    .textStyle(.sheetTitle)
                    .foregroundStyle(Token.text)
                    .lineLimit(2)
                if let author {
                    Text(author)
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                }
            }
        }
    }
}

extension ReviewPage where Sharing == EmptyView {
    /// A review kept to yourself.
    init(
        title: String, author: String?, stars: Binding<Int>, text: Binding<String>,
        @ViewBuilder cover: () -> Cover, save: @escaping () -> Void
    ) {
        self.init(title: title, author: author, stars: stars, text: text, cover: cover, sharing: { EmptyView() }, save: save)
    }
}

/// Five stars to click, or the keys 1 to 5. It has the keyboard when the
/// page opens; Tab goes on to the words.
private struct StarPicker: View {
    @Binding var stars: Int
    /// Beside them while none is chosen.
    var hint: String?
    /// Tab was pressed. Left to itself, it stays on the stars.
    let next: () -> Void

    @FocusState private var isFocused: Bool

    private static let words = ["", "Not for me", "It was fine", "Good", "Really good", "Loved it"]

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            HStack(spacing: 3) {
                ForEach(1 ... 5, id: \.self) { star in
                    Text("★")
                        .font(Token.sans(30, 400))
                        .foregroundStyle(star <= stars ? Token.text : Token.rule)
                        // The star you are on again takes it off.
                        .onTapGesture { stars = stars == star ? star - 1 : star }
                }
            }
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .focusRing(isFocused, in: RoundedRectangle(cornerRadius: Token.Radius.md))
            .onKeyPress(characters: CharacterSet(charactersIn: "12345")) { press in
                stars = Int(press.characters) ?? stars
                return .handled
            }
            .onKeyPress(.tab) {
                next()
                return .handled
            }
            .accessibilityElement()
            .accessibilityLabel("Rating")
            .accessibilityValue(stars == 1 ? "1 star" : "\(stars) stars")
            .accessibilityAdjustableAction { direction in
                stars = min(max(stars + (direction == .increment ? 1 : -1), 0), 5)
            }
            if let line = stars > 0 ? "\(stars)/5 · \(Self.words[stars])" : hint {
                Text(line)
                    .textStyle(.footnote)
                    .foregroundStyle(Token.textMuted)
            }
        }
        .onAppear { isFocused = true }
    }
}
