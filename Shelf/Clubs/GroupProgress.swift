import SwiftUI

// Where everyone is in a group's book: one line with a face for each
// place people have reached, which opens into a bar for each person.

/// One reader of a group book, as the progress row needs them.
struct BookPlace: Identifiable, Hashable {
    let id: String
    let name: String
    let face: Face
    /// 0...1 through the book.
    let progress: Double
    let isYou: Bool

    var percent: Int { Int((min(max(progress, 0), 1) * 100).rounded()) }
    /// The reader does not always land on exactly 1 at the last page.
    var isDone: Bool { progress >= ProfileTitle.done }
}

/// People at nearly the same place, drawn as one mark so that faces
/// never pile up.
struct PlaceGroup: Identifiable, Equatable {
    let places: [BookPlace]
    var id: String { places[0].id }

    var you: BookPlace? { places.first(where: \.isYou) }
    var others: [BookPlace] { places.filter { !$0.isYou } }

    /// Where the mark goes, 0...1: on you if you are in it, else the
    /// middle of the group.
    var centre: Double {
        if let you { return you.progress }
        let spots = places.map(\.progress)
        return ((spots.min() ?? 0) + (spots.max() ?? 0)) / 2
    }

    /// Everyone by how far they are, grouped with the person before them
    /// while less than nine points separate the two.
    static func groups(_ places: [BookPlace]) -> [PlaceGroup] {
        var result: [[BookPlace]] = []
        for place in places.sorted(by: { ($0.progress, $0.id) < ($1.progress, $1.id) }) {
            if let last = result.last?.last, (place.progress - last.progress) * 100 < 9 {
                result[result.count - 1].append(place)
            } else {
                result.append([place])
            }
        }
        return result.map(PlaceGroup.init)
    }
}

/// "Where everyone is": the line, and under it each person's bar once it
/// has been clicked.
struct GroupProgressRow: View {
    let places: [BookPlace]
    /// "Chapter 18 of 31", when this Mac can work it out.
    let chapter: (Double) -> String?

    @State private var open = false

    /// The grey of a count and a tick, opaque because it covers a face.
    private static let bubble = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.24, alpha: 1) : UIColor(rgb: 0xEDEDEB)
    })

    private var you: BookPlace? { places.first(where: \.isYou) }

    var body: some View {
        VStack(spacing: 0) {
            Button { withAnimation(.snappy(duration: 0.25)) { open.toggle() } } label: {
                track
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            .help("Where everyone is")
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Where everyone is")
            .accessibilityValue(spoken)
            .accessibilityHint(open ? "Closes the list" : "Shows each person")

            if open {
                VStack(spacing: 0) {
                    ForEach(places.sorted { ($0.progress, $1.name) > ($1.progress, $0.name) }) { person($0) }
                }
                .padding(.top, 2)
                .padding(.bottom, 10)
                .overlay(alignment: .top) { Hairline() }
                .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var spoken: String {
        places.sorted { $0.progress > $1.progress }
            .map { "\($0.isYou ? "You" : $0.name) \($0.isDone ? "finished" : "\($0.percent)%")" }
            .joined(separator: ", ")
    }

    // MARK: The line

    private var track: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(Token.text.opacity(0.08))
                    .frame(width: width, height: 4)
                    .offset(y: 13)
                if let you, you.progress > 0 {
                    Capsule()
                        .fill(Token.accentFill)
                        .frame(width: x(you.progress, width), height: 4)
                        .offset(y: 13)
                }
                if !places.contains(where: \.isDone) {
                    Image(systemName: "flag")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Token.accent)
                        .frame(width: 20, height: 20)
                        .background(Token.accentWash, in: Circle())
                        .offset(x: width - 20, y: 5)
                }
                ForEach(PlaceGroup.groups(places)) { group in
                    mark(group)
                        .position(x: x(group.centre, width), y: 15)
                        .zIndex(group.you == nil ? 1 : 2)
                }
            }
        }
        .frame(height: 30)
    }

    /// The line starts and stops short of the edges, so a face at either
    /// end is whole.
    private func x(_ progress: Double, _ width: CGFloat) -> CGFloat {
        width * (0.04 + min(max(progress, 0), 1) * 0.9)
    }

    @ViewBuilder
    private func mark(_ group: PlaceGroup) -> some View {
        if let you = group.you {
            face(you)
                .overlay(alignment: .topLeading) {
                    if !group.others.isEmpty {
                        Text("+\(group.others.count)")
                            .font(Token.sans(10, 540))
                            .foregroundStyle(Token.text)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 18, minHeight: 18, maxHeight: 18)
                            .background(Self.bubble, in: Capsule())
                            .overlay(Capsule().strokeBorder(Token.background, lineWidth: 2))
                            .fixedSize()
                            .offset(x: 16, y: -8)
                    }
                }
        } else if group.others.count == 1 {
            let person = group.others[0]
            face(person)
                .overlay(alignment: .bottomTrailing) {
                    if person.isDone {
                        Image(systemName: "checkmark")
                            .font(.system(size: 7, weight: .heavy))
                            .foregroundStyle(Token.text)
                            .frame(width: 13, height: 13)
                            .background(Self.bubble, in: Circle())
                            .background { Circle().fill(Token.background).padding(-2) }
                            .offset(x: 4, y: 4)
                    }
                }
        } else {
            Text("\(group.others.count)")
                .font(Token.sans(11, 540))
                .foregroundStyle(Token.text)
                .padding(.horizontal, 6)
                .frame(minWidth: 24, minHeight: 24, maxHeight: 24)
                .background(Self.bubble, in: Capsule())
                .overlay(Capsule().strokeBorder(Token.background, lineWidth: 2))
        }
    }

    private func face(_ place: BookPlace) -> some View {
        ColourDot(place.face, size: 20)
            .padding(2)
            .background(place.isYou ? Token.accentFill : Token.background, in: Circle())
            .background { if place.isYou { Circle().fill(Token.background).padding(-2) } }
    }

    // MARK: The list

    private func person(_ place: BookPlace) -> some View {
        HStack(spacing: 12) {
            ColourDot(place.face, size: 30)
                .selectionRing(place.isYou, gap: 2)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(place.isYou ? "You" : place.name)
                        .font(Token.sans(14, place.isYou ? 540 : 480))
                        .foregroundStyle(Token.text)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !place.isDone, let chapter = chapter(place.progress) {
                        Text(chapter)
                            .font(Token.sans(12, 340))
                            .foregroundStyle(Token.textMuted)
                            .lineLimit(1)
                    }
                }
                HStack(spacing: 8) {
                    GeometryReader { proxy in
                        Capsule().fill(Token.text.opacity(0.08))
                        Capsule()
                            .fill(place.isYou ? Token.accentFill : Token.text.opacity(0.32))
                            .frame(width: proxy.size.width * (place.isDone ? 1 : min(max(place.progress, 0), 1)))
                    }
                    .frame(height: 4)
                    Text(place.isDone ? "Done" : "\(place.percent)%")
                        .font(Token.sans(12, 540))
                        .foregroundStyle(place.isYou ? Token.accent : Token.text)
                        .frame(minWidth: 32, alignment: .trailing)
                }
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}
