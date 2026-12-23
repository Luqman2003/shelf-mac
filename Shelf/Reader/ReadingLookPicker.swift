import SwiftUI

/// "Choose how pages look": a glass card over the first book's first page,
/// asked once. Each choice is applied to the page behind it as it is
/// clicked, so the reader tries both on real text before starting.
/// Comfortable is chosen to begin with, and Settings › Reader can change
/// it any time.
extension BookReader {
    /// Shown while the question is open, for a book (a comic has no type
    /// to set) opened to read rather than to visit a comment.
    var asksForLook: Bool {
        !lookPicked && publication != nil && !isComic && !isVisiting
    }

    /// The look the page is in now, if it is one.
    var currentLook: ReadingLook? {
        ReadingLook.matching(fontSize: fontSize, lineHeight: lineHeight, margins: margins)
    }

    @ViewBuilder
    var lookPicker: some View {
        if asksForLook {
            ReadingLookCard(
                current: currentLook,
                palette: chrome,
                pick: pickLook,
                start: { withAnimation(fade) { lookPicked = true } }
            )
            .frame(width: 480)
            .padding(.bottom, 20)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .transition(.opacity)
            .onAppear {
                // One of the two is always chosen, Comfortable to begin
                // with: settings made before the looks existed become
                // Comfortable here, and Compact is a click away.
                if currentLook == nil { pickLook(.comfortable) }
            }
        }
    }

    /// Sets the page in `look` and shows it at once.
    func pickLook(_ look: ReadingLook) {
        fontSize = look.points / 16
        lineHeight = look.lineHeight
        margins = look.margins
        paragraphs = look.paragraphs
    }
}

/// The card itself: a title, a line, the two looks side by side and
/// "Start reading".
private struct ReadingLookCard: View {
    let current: ReadingLook?
    let palette: ReaderPalette
    let pick: (ReadingLook) -> Void
    let start: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Choose how pages look")
                    .font(Token.sans(17, 540))
                    .foregroundStyle(palette.ink)
                Text("Try both here. You can change it later in Reader settings.")
                    .font(Token.sans(13, 400))
                    .foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 4)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            HStack(spacing: 3) {
                ForEach(ReadingLook.allCases) { look in
                    option(look)
                }
            }
            .padding(3)
            .background(palette.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            Button(action: start) {
                Text("Start reading")
            }
            .buttonStyle(.shelf)
        }
        .padding(16)
        .shelfGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .background { keys }
    }

    /// ← and → choose between the two, and Return starts.
    private var keys: some View {
        HeldKeys(keys: [
            HeldKey(input: "\r", run: start),
            HeldKey(input: UIKeyCommand.inputLeftArrow) { pick(.comfortable) },
            HeldKey(input: UIKeyCommand.inputRightArrow) { pick(.compact) },
        ])
    }

    private func option(_ look: ReadingLook) -> some View {
        let on = current == look
        return Button {
            withAnimation(.snappy(duration: 0.2)) { pick(look) }
        } label: {
            HStack(spacing: 9) {
                ReadingLookGlyph(look: look)
                    .frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(look.label)
                        .font(Token.sans(15, 540))
                    Text(look.short)
                        .font(Token.sans(11, 400))
                        .opacity(0.7)
                }
            }
            .foregroundStyle(on ? palette.accent : palette.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(palette.surface)
                        .shadow(color: .black.opacity(0.14), radius: 2, y: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: 13, style: .continuous)))
        .accessibilityLabel(look.label)
        .accessibilityHint(look.detail)
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }
}

/// A look's glyph on a 24-point grid, as the design draws it: a page,
/// with three thick lines for Comfortable or six thin ones for Compact,
/// the last line of each short.
struct ReadingLookGlyph: View {
    let look: ReadingLook

    var body: some View {
        Canvas { context, size in
            let unit = min(size.width, size.height) / 24
            let page = Path(roundedRect: CGRect(x: 4.5 * unit, y: 2.5 * unit, width: 15 * unit, height: 19 * unit), cornerRadius: 2.6 * unit)
            context.stroke(page, with: .foreground, style: StrokeStyle(lineWidth: 1.5 * unit))

            var lines = Path()
            let rows: [(y: CGFloat, from: CGFloat, to: CGFloat)]
            let width: CGFloat
            switch look {
            case .comfortable:
                rows = [(7.5, 7.5, 16.5), (12, 7.5, 16.5), (16.5, 7.5, 13)]
                width = 1.9
            case .compact:
                rows = [6.4, 8.8, 11.2, 13.6, 16].map { ($0, 8.5, 15.5) } + [(18.4, 8.5, 12.5)]
                width = 1.15
            }
            for row in rows {
                lines.move(to: CGPoint(x: row.from * unit, y: row.y * unit))
                lines.addLine(to: CGPoint(x: row.to * unit, y: row.y * unit))
            }
            context.stroke(lines, with: .foreground, style: StrokeStyle(lineWidth: width * unit, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}
