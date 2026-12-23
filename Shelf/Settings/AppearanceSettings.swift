import SwiftUI
import UIKit

/// Settings › Appearance: the theme, the accent, the app icon, and how
/// the Library lays out its books.
///
/// Every choice is the same defaults key the screen it changes reads,
/// so a change shows the moment you go back.
struct AppearanceSettings: View {
    @AppStorage("theme") private var theme = Theme.auto.rawValue
    @AppStorage("accent") private var accent = Accent.defaultID
    @AppStorage("library.layout") private var layout: LibraryView.Layout = .grid
    @AppStorage(CoverSize.key) private var coverSize = CoverSize.medium
    @AppStorage("library.sort") private var sort: LibraryView.Sort = .recent
    @AppStorage("library.titles") private var showTitles: Bool = true
    @AppStorage("library.progressBar") private var progressBar: Bool = false
    @AppStorage(ReadingNowStyle.key) private var readingNow: ReadingNowStyle = .stack
    @AppStorage(AppIconChoice.optionKey) private var iconOption: AppIconChoice.Option = .dynamic
    @AppStorage(AppIconChoice.darkKey) private var iconDark = false
    @AppStorage(AppIconChoice.chillKey) private var iconChill = false

    @State private var pickingColour = false

    var body: some View {
        ShelfPage(title: "Appearance") {
            PageSection(title: "Theme") { themes }
            PageSection(title: "Accent") { accents }
            PageSection(title: "App icon") { appIconRow }
            PageSection(title: "Library") {
                DropdownRow(
                    title: "Reading now",
                    selection: $readingNow,
                    options: ReadingNowStyle.allCases.map { ($0, $0.label) },
                    detail: { $0.detail }
                )
                DropdownRow(title: "Layout", selection: $layout, options: [(.grid, "Grid"), (.list, "List")])
                DropdownRow(title: "Cover size", selection: $coverSize, options: CoverSize.allCases.map { ($0, $0.label) })
                    // A list has one size; the choice waits for the grid.
                    .disabled(layout == .list)
                    .opacity(layout == .list ? 0.4 : 1)
                DropdownRow(title: "Sort by", selection: $sort, options: LibraryView.Sort.allCases.map { ($0, $0.label) })
                ToggleRow(title: "Titles under covers", detail: "Show the title below each book", isOn: $showTitles)
                ToggleRow(title: "Progress as a bar", detail: "Show a bar beside the percentage", isOn: $progressBar)
            }
        }
        .shelfSheet(isPresented: $pickingColour) { ColourSheet(use: useColour) }
    }

    // MARK: Theme

    /// Auto first: it is the one that follows the Mac, and the other
    /// four are the design's own, in its order: Light, Dark, Dim,
    /// E-reader.
    private var themes: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: Theme.allCases.count), spacing: 12) {
            ForEach(Theme.allCases) { option in
                let on = theme == option.rawValue
                Button {
                    Theme.current = option
                    theme = option.rawValue
                } label: {
                    VStack(spacing: 8) {
                        ThemeSwatch(theme: option)
                            .selectionRing(on, gap: 2, radius: Token.cardRadius)
                        Text(option.label)
                            .font(Token.sans(12, on ? 540 : 340))
                            .foregroundStyle(on ? Token.accent : Token.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.cardRadius)))
                .accessibilityLabel(option.label)
                .accessibilityHint(option.detail)
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
        }
        .padding(.top, 2)
    }

    // MARK: Accent

    private var accents: some View {
        HStack(spacing: 4) {
            ForEach(Accent.presets) { option in
                swatch(id: option.id, name: option.name, hex: option.hex)
            }
            if let custom = Accent.custom {
                swatch(id: Accent.current, name: "Your color", hex: custom)
            }
            Button {
                pickingColour = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Token.text)
                    .frame(width: 32, height: 32)
                    .overlay {
                        Circle().strokeBorder(Token.rule, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    }
                    .frame(width: Token.touchTarget, height: Token.touchTarget)
                    .contentShape(Circle())
            }
            .buttonStyle(.drawn(in: Circle()))
            .help("Add a color")
            .accessibilityLabel("Add a color")
        }
        .padding(.leading, -6)
    }

    private func swatch(id: String, name: String, hex: UInt32) -> some View {
        let on = accent == id
        return Button {
            Accent.current = id
            accent = id
            AppIconChoice.apply()
        } label: {
            Circle()
                .fill(Color(hex: hex))
                .frame(width: 32, height: 32)
                .selectionRing(on, color: Color(hex: hex), gap: 3)
                .frame(width: Token.touchTarget, height: Token.touchTarget)
                .contentShape(Circle())
        }
        .buttonStyle(.drawn(in: Circle()))
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }

    /// Taken once the picker has gone: changing the accent rebuilds
    /// every view, the picker's own sheet with them.
    private func useColour(_ colour: Color) {
        let id = Accent.id(for: colour)
        Accent.current = id
        accent = id
        AppIconChoice.apply()
    }

    // MARK: App icon

    /// The icon in the Dock, small, with what it is; opens the
    /// App icon page.
    private var appIconRow: some View {
        NavigationLink {
            AppIconPage()
        } label: {
            HStack(spacing: 14) {
                AppIconTile(image: AppIconChoice.preview(iconOption, dark: iconDark, chill: iconChill), size: 48)
                    .id("\(iconOption.rawValue)\(iconDark)\(iconChill)\(accent)")
                VStack(alignment: .leading, spacing: 2) {
                    Text(iconOption == .blackAndWhite ? "Black & white" : iconOption.name)
                        .textStyle(.body)
                        .foregroundStyle(Token.text)
                    Text(iconOption.detail)
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Token.textMuted)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { Hairline() }
        }
        .buttonStyle(.row)
        .accessibilityLabel("App icon")
        .accessibilityValue(iconOption.name)
    }
}

/// A theme drawn small: its canvas, a heading and three lines of its
/// ink. Auto is Light and Dark side by side.
private struct ThemeSwatch: View {
    let theme: Theme

    var body: some View {
        Group {
            if theme == .auto {
                page(Theme.light.palette(dark: false))
                    .overlay {
                        page(Theme.dark.palette(dark: true))
                            .mask { HStack(spacing: 0) { Color.clear; Color.black } }
                    }
            } else {
                page(theme.palette(dark: theme == .dark || theme == .dim))
            }
        }
        .frame(height: 50)
        .clipShape(RoundedRectangle(cornerRadius: Token.cardRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Token.cardRadius).strokeBorder(Token.rule, lineWidth: Token.hairline)
        }
    }

    private func page(_ palette: Theme.Palette) -> some View {
        let ink = Color(hex: palette.ink)
        return GeometryReader { proxy in
            let width = proxy.size.width - 20
            VStack(alignment: .leading, spacing: 4) {
                Capsule().fill(ink).frame(width: width * 0.55, height: 4)
                ForEach([0.92, 0.8, 0.88], id: \.self) { share in
                    Capsule().fill(ink.opacity(0.35)).frame(width: width * share, height: 3)
                }
            }
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
        }
        .background(Color(hex: palette.canvas))
    }
}

/// "Add a color": a grid to pick from, and the system's own colors for
/// any other. Nothing changes until its button is pressed.
private struct ColourSheet: View {
    let use: (Color) -> Void

    @Environment(\.closeCard) private var closeCard
    @State private var picked = Color(hex: Accent.fill)

    var body: some View {
        SheetPage(title: "Add a color") {
            ColourGrid(picked: $picked)
            ColorPicker("Any other color", selection: $picked, supportsOpacity: false)
                .textStyle(.body)
                .foregroundStyle(Token.text)
        } foot: {
            Button("Use this color") {
                use(picked)
                closeCard()
            }
            .buttonStyle(.shelf(.primary))
            .returnShortcut()
        }
    }
}

/// Twelve hues across, from deep to light.
private struct ColourGrid: View {
    @Binding var picked: Color

    private let hues = (0..<12).map { Double($0) / 12 }
    private let shades: [(saturation: Double, brightness: Double)] = [
        (1, 0.45), (0.95, 0.65), (0.85, 0.85), (0.7, 0.95), (0.45, 1),
    ]

    var body: some View {
        Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach(shades, id: \.brightness) { shade in
                GridRow {
                    ForEach(hues, id: \.self) { hue in
                        cell(Color(hue: hue, saturation: shade.saturation, brightness: shade.brightness))
                    }
                }
            }
        }
    }

    private func cell(_ colour: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        let on = picked == colour
        return Button { picked = colour } label: {
            shape
                .fill(colour)
                .frame(height: 32)
                .overlay {
                    if on { shape.strokeBorder(Token.background, lineWidth: 2).padding(2) }
                }
                .contentShape(shape)
        }
        .buttonStyle(.drawn(in: shape))
        .accessibilityLabel(UIColor(colour).accessibilityName)
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }
}
