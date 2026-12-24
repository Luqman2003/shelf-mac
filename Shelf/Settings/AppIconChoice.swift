import SwiftUI
import UIKit

/// The app icon: C5, two standing books on a colored tile. Picked in
/// Settings › Appearance › App icon, with two switches over every option:
/// Dark icon (black books with white lines) and Chill guy (Miruku's face
/// on the leaning book).
///
/// Each option is a picture in Assets.xcassets, named
/// `IconPreview-<color>-<light|dark>[-chill]`. A Mac app has no alternate
/// icons, so Shelf draws the choice in the Dock while it runs, and its
/// Dock plug-in does while it does not (see DockTile). Finder always shows
/// the app's own: a sandboxed app may not change its own file.
/// Purple, light, no face is the app's own icon, so choosing it puts the
/// default back.
enum AppIconChoice {
    enum Option: String, CaseIterable, Identifiable {
        case dynamic, purple, red, orange, yellow, green, teal, blue, pink
        case blackAndWhite = "black-and-white"

        var id: String { rawValue }

        var name: String {
            switch self {
            case .dynamic: "Dynamic"
            case .blackAndWhite: "B&W"
            default: rawValue.capitalized
            }
        }

        /// What the large preview says under the name.
        var detail: String {
            switch self {
            case .dynamic: "Follows your accent color"
            case .blackAndWhite: "No color"
            default: "A \(rawValue) tile"
            }
        }

        /// The tile's color, for the fixed options.
        var hex: UInt32? {
            switch self {
            case .dynamic, .blackAndWhite: nil
            case .purple: 0x6F36FF
            case .red: 0xE5484D
            case .orange: 0xF76B15
            case .yellow: 0xFFC53D
            case .green: 0x30A46C
            case .teal: 0x12A594
            case .blue: 0x0090FF
            case .pink: 0xE93D82
            }
        }

        /// The color whose artwork this option shows: Dynamic takes the
        /// one nearest the accent.
        var artwork: Option {
            guard self == .dynamic else { return self }
            return AppIconChoice.nearest(to: Accent.fill)
        }
    }

    static let optionKey = "appIcon.option"
    static let darkKey = "appIcon.dark"
    static let chillKey = "appIcon.chill"

    static var option: Option {
        Option(rawValue: UserDefaults.standard.string(forKey: optionKey) ?? "") ?? .dynamic
    }

    static var dark: Bool { UserDefaults.standard.bool(forKey: darkKey) }
    static var chill: Bool { UserDefaults.standard.bool(forKey: chillKey) }

    /// The fixed color closest to `hex`, for Dynamic: the accent's own
    /// when it is one of them, the nearest for a color of your own.
    static func nearest(to hex: UInt32) -> Option {
        func rgb(_ v: UInt32) -> (Double, Double, Double) {
            (Double((v >> 16) & 0xFF), Double((v >> 8) & 0xFF), Double(v & 0xFF))
        }
        let target = rgb(hex)
        let colored = Option.allCases.filter { $0.hex != nil }
        return colored.min { a, b in
            func distance(_ o: Option) -> Double {
                let c = rgb(o.hex!)
                return pow(c.0 - target.0, 2) + pow(c.1 - target.1, 2) + pow(c.2 - target.2, 2)
            }
            return distance(a) < distance(b)
        } ?? .purple
    }

    /// The file name an option is drawn from: "teal-dark-chill".
    static func file(_ option: Option, dark: Bool, chill: Bool) -> String {
        "\(option.artwork.rawValue)-\(dark ? "dark" : "light")\(chill ? "-chill" : "")"
    }

    /// The small copy of an option's icon, for drawing in the app.
    static func preview(_ option: Option, dark: Bool, chill: Bool) -> Image {
        Image("IconPreview-" + file(option, dark: dark, chill: chill))
    }

    @MainActor private static var inDock = DockIconMessage.standard

    /// Puts the chosen icon in the Dock, if it is not there already.
    /// Called when a choice changes, when the accent changes (Dynamic
    /// follows it) and when the app comes to the front.
    @MainActor
    static func apply() {
        let wanted = file(option, dark: dark, chill: chill)
        DockPlugIn.tell(wanted)
        guard inDock != wanted else { return }
        inDock = wanted
        DockIcon.set(wanted == DockIconMessage.standard ? nil : UIImage(named: "IconPreview-" + wanted))
    }
}

/// The app's icon in the Dock. AppKit has it, and Catalyst cannot import
/// AppKit, so its public classes are asked for by name.
@MainActor
private enum DockIcon {
    /// Nil puts the app's own icon back.
    static func set(_ tile: UIImage?) {
        guard let app = (NSClassFromString("NSApplication") as? NSObject.Type)?.value(forKey: "sharedApplication") as? NSObject
        else { return }
        app.setValue(tile.flatMap(image), forKey: "applicationIconImage")
    }

    /// The tile as an `NSImage`, shaped as macOS shapes an icon: the Dock
    /// draws what it is given as it is.
    private static func image(of tile: UIImage) -> NSObject? {
        let side: CGFloat = 512
        let frame = DockIconMessage.tile(in: side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let png = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).pngData { _ in
            UIBezierPath(roundedRect: frame, cornerRadius: frame.width * AppIconTile.corner).addClip()
            tile.draw(in: frame)
        }
        guard let bitmap = (NSClassFromString("NSBitmapImageRep") as? NSObject.Type)?
            .perform(NSSelectorFromString("imageRepWithData:"), with: png)?.takeUnretainedValue(),
            let image = (NSClassFromString("NSImage") as? NSObject.Type)?.init()
        else { return nil }
        image.perform(NSSelectorFromString("addRepresentation:"), with: bitmap)
        return image
    }
}

/// The plug-in that keeps the icon in the Dock once Shelf has quit.
@MainActor
private enum DockPlugIn {
    /// Messages between apps. Catalyst hides the class, not what it is: a
    /// notification center like any other.
    private static let center = (NSClassFromString("NSDistributedNotificationCenter") as? NSObject.Type)?
        .value(forKey: "defaultCenter") as? NotificationCenter
    private static var answering: (any NSObjectProtocol)?
    private static var chosen = DockIconMessage.standard

    static func tell(_ file: String) {
        guard let center, let app = Bundle.main.bundleIdentifier else { return }
        chosen = file
        center.post(name: DockIconMessage.chosen(app), object: file)
        guard answering == nil else { return }
        answering = center.addObserver(forName: DockIconMessage.wanted(app), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { center.post(name: DockIconMessage.chosen(app), object: chosen) }
        }
    }
}

/// An app icon drawn in the app, masked the way macOS masks it.
struct AppIconTile: View {
    static let corner = DockIconMessage.corner

    let image: Image
    var size: CGFloat
    /// A hairline, so a white tile reads on a white page.
    var outlined = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * Self.corner, style: .continuous)
        image
            .resizable()
            .frame(width: size, height: size)
            .clipShape(shape)
            .overlay {
                if outlined { shape.strokeBorder(Token.border, lineWidth: Token.hairline) }
            }
            .accessibilityHidden(true)
    }
}

/// Settings › Appearance › App icon.
struct AppIconPage: View {
    @AppStorage(AppIconChoice.optionKey) private var option: AppIconChoice.Option = .dynamic
    @AppStorage(AppIconChoice.darkKey) private var dark = false
    @AppStorage(AppIconChoice.chillKey) private var chill = false
    /// Read so Dynamic redraws when the accent changes.
    @AppStorage("accent") private var accent = Accent.defaultID

    var body: some View {
        ShelfPage(title: "App icon", spacing: 28) {
            Text("Pick how Shelf looks in the Dock.")
                .textStyle(.callout)
                .foregroundStyle(Token.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, -16)

            VStack(spacing: 12) {
                AppIconTile(image: AppIconChoice.preview(option, dark: dark, chill: chill), size: 128)
                    .id("\(option.rawValue)\(dark)\(chill)\(accent)")
                VStack(spacing: 2) {
                    Text(option == .blackAndWhite ? "Black & white" : option.name)
                        .textStyle(.headline)
                        .foregroundStyle(Token.text)
                    Text(option.detail)
                        .textStyle(.subhead)
                        .foregroundStyle(Token.textMuted)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)

            VStack(spacing: 0) {
                ToggleRow(title: "Dark icon", detail: "Dark books with white lines", isOn: $dark)
                ToggleRow(title: "Chill guy", detail: "A little face. Miruku says hi.", isOn: $chill)
            }
            .overlay(alignment: .top) { Hairline() }

            PageSection(title: "Style") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 18) {
                    ForEach(AppIconChoice.Option.allCases) { choice in
                        tile(choice)
                    }
                }
                .padding(.top, 4)
            }
        }
        .onChange(of: option) { AppIconChoice.apply() }
        .onChange(of: dark) { AppIconChoice.apply() }
        .onChange(of: chill) { AppIconChoice.apply() }
    }

    private func tile(_ choice: AppIconChoice.Option) -> some View {
        let on = option == choice
        return Button { option = choice } label: {
            VStack(spacing: 8) {
                AppIconTile(image: AppIconChoice.preview(choice, dark: dark, chill: chill), size: 68, outlined: !on)
                    .padding(2)
                    .background(Token.background, in: RoundedRectangle(cornerRadius: 72 * 0.2237, style: .continuous))
                    .overlay {
                        if on {
                            RoundedRectangle(cornerRadius: 76 * 0.2237, style: .continuous)
                                .strokeBorder(Token.accentFill, lineWidth: 2)
                                .padding(-2)
                        }
                    }
                    .padding(2)
                Text(choice.name)
                    .font(Token.sans(12, on ? 540 : 340))
                    .foregroundStyle(on ? Token.accent : Token.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.drawn(in: RoundedRectangle(cornerRadius: Token.Radius.md)))
        .accessibilityLabel(choice == .blackAndWhite ? "Black and white" : choice.name)
        .accessibilityHint(choice.detail)
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }
}
