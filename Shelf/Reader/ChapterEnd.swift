import SwiftUI

/// What is past the end of a chapter, when it is not simply the next page.
///
/// A manga chapter is its own book in the library, so the next is another
/// `Work`. A novel read in continuous scroll has its chapters inside one
/// book, each scrolling by itself. A novel whose pages turn has no such end:
/// its pages run on from one chapter to the next.
struct ChapterNeighbor: Equatable {
    enum Place: Equatable {
        /// Another chapter of the series.
        case work(Work.ID)
        /// Another part of this book, by its place in the reading order.
        case section(Int)
    }

    let place: Place
    /// "Chapter 5".
    let label: String
    /// The chapter's own title, when it has one besides its number.
    var title: String?
}

/// The card that shows at the end of a chapter, in place of a next page.
struct ChapterEnd: Equatable {
    enum State: Equatable { case ready, opening, unavailable }

    /// Which end: forward past the last page, or back past the first.
    let way: ReadingWay
    /// The chapter being read, "Chapter 4".
    let current: String?
    /// Nil at the end of the book or the series.
    let neighbor: ChapterNeighbor?
    var state = State.ready

    var eyebrow: String {
        guard neighbor != nil else { return way == .forward ? "Last chapter" : "First chapter" }
        let edge = way == .forward ? "End" : "Start"
        return "\(edge) of \(current?.lowercasedFirst ?? "chapter")"
    }

    var button: String? {
        guard let neighbor else { return nil }
        return switch state {
        case .ready: "\(way == .forward ? "Next" : "Previous"): \(neighbor.label)"
        case .opening: "Opening \(neighbor.label)…"
        case .unavailable: "Try again"
        }
    }

    var message: String? {
        guard let neighbor, state == .unavailable else { return nil }
        return "\(neighbor.label) isn’t downloaded."
    }
}

private extension String {
    /// "chapter 4", for the middle of a line.
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

struct ChapterEndCard: View {
    let end: ChapterEnd
    let palette: ReaderPalette
    let open: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text(end.eyebrow)
                .textStyle(.eyebrow)
                .foregroundStyle(palette.muted)
            if let title = end.neighbor?.title, title != end.neighbor?.label {
                Text(title)
                    .textStyle(.section)
                    .foregroundStyle(palette.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            }
            if let message = end.message {
                Text(message)
                    .textStyle(.footnote)
                    .foregroundStyle(palette.muted)
            }
            if let button = end.button {
                Button(action: open) {
                    HStack(spacing: 8) {
                        if end.state == .opening {
                            ProgressView().controlSize(.small).tint(palette.onAccent)
                        }
                        Text(button)
                    }
                }
                .buttonStyle(.shelf(.primary, fullWidth: false))
                .disabled(end.state == .opening)
            }
        }
        .padding(24)
        .frame(width: 360)
        .pageCard(palette, radius: 20)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

extension View {
    /// An opaque card over the page, in the page's colors: Chapters,
    /// Reading options, the end of a chapter.
    func pageCard(_ palette: ReaderPalette, radius: CGFloat = 14) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(palette.surface, in: shape)
            .overlay { shape.strokeBorder(palette.line, lineWidth: Token.hairline) }
            .clipShape(shape)
            .shadow(color: .black.opacity(0.18), radius: 24, y: 10)
    }
}
