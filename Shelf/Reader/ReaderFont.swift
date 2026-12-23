import CoreText
import ReadiumNavigator
import ReadiumShared
import SwiftUI
import UIKit

/// The faces a book can be set in: the four the design offers, bundled
/// with the app, Georgia from iOS, and any font file you add.
///
/// The page is a web view, so a bundled font is invisible to it until it
/// is declared to Readium (`declarations()`), which serves the file to
/// the page and writes the `@font-face` rules. Georgia is the one face
/// the web view already has.
enum ReaderFont: Hashable, Identifiable, RawRepresentable {
    case newsreader, literata, atkinson, courier, georgia
    /// A font you added, by its family name.
    case custom(String)

    static let builtIn: [ReaderFont] = [.newsreader, .literata, .atkinson, .courier, .georgia]

    /// Everything to choose from, the fonts you added last.
    static var allCases: [ReaderFont] {
        builtIn + CustomFonts.all().map { .custom($0.family) }
    }

    /// A choice saved before the redesign (New York, Palatino, System)
    /// has no match and falls back to the default; Georgia keeps its
    /// name and so stays chosen.
    init?(rawValue: String) {
        switch rawValue {
        case "newsreader": self = .newsreader
        case "literata": self = .literata
        case "atkinson": self = .atkinson
        case "courier": self = .courier
        case "georgia": self = .georgia
        default:
            guard rawValue.hasPrefix("custom:") else { return nil }
            self = .custom(String(rawValue.dropFirst("custom:".count)))
        }
    }

    var rawValue: String {
        switch self {
        case .newsreader: "newsreader"
        case .literata: "literata"
        case .atkinson: "atkinson"
        case .courier: "courier"
        case .georgia: "georgia"
        case let .custom(family): "custom:\(family)"
        }
    }

    var id: String { rawValue }

    /// The name on its tile, short enough for a fifth of the row.
    var label: String {
        switch self {
        case .newsreader: "Newsreader"
        case .literata: "Literata"
        case .atkinson: "Atkinson"
        case .courier: "Courier"
        case .georgia: "Georgia"
        case let .custom(family): family
        }
    }

    /// The face to use: a font you added and later removed is
    /// Newsreader again rather than whatever the web view falls back on.
    var resolved: ReaderFont {
        if case let .custom(family) = self, !CustomFonts.all().contains(where: { $0.family == family }) {
            return .newsreader
        }
        return self
    }

    /// What the page's CSS asks for.
    var family: FontFamily {
        switch resolved {
        case .newsreader: FontFamily(rawValue: "Newsreader")
        case .literata: FontFamily(rawValue: "Literata")
        case .atkinson: FontFamily(rawValue: "Atkinson Hyperlegible")
        case .courier: FontFamily(rawValue: "Courier Prime")
        case .georgia: FontFamily(rawValue: "Georgia")
        case let .custom(family): FontFamily(rawValue: family)
        }
    }

    /// The face in SwiftUI, for its tile and the sample paragraph.
    func font(_ size: CGFloat, weight: CGFloat = 400) -> Font {
        switch resolved {
        case .newsreader: Token.serifFont(size, weight: weight)
        case .literata: Token.face("Literata-Regular", size, weight: weight)
        case .atkinson: Token.face(weight >= 600 ? "AtkinsonHyperlegible-Bold" : "AtkinsonHyperlegible-Regular", size)
        case .courier: Token.face(weight >= 600 ? "CourierPrime-Bold" : "CourierPrime-Regular", size)
        case .georgia: Token.face(weight >= 600 ? "Georgia-Bold" : "Georgia", size)
        case let .custom(family):
            Token.face(CustomFonts.all().first { $0.family == family }?.postScriptName ?? family, size)
        }
    }

    /// The same face, for the reader's own type panel.
    var sample: Font { font(15) }

    // MARK: Declared to Readium

    /// Every face the page might be asked for, with the files that make
    /// it up. Passed to the navigator when a book opens, so a font added
    /// in Settings is there for the next book opened.
    static func declarations() -> [AnyHTMLFontFamilyDeclaration] {
        func bundled(_ name: String) -> FileURL? {
            Bundle.main.url(forResource: name, withExtension: "ttf").flatMap { FileURL(url: $0) }
        }
        func declare(_ font: ReaderFont, _ faces: [CSSFontFace]) -> AnyHTMLFontFamilyDeclaration? {
            faces.isEmpty ? nil : CSSFontFamilyDeclaration(fontFamily: font.family, fontFaces: faces).eraseToAnyHTMLFontFamilyDeclaration()
        }
        func statics(_ prefix: String) -> [CSSFontFace] {
            [
                ("Regular", CSSFontStyle.normal, CSSStandardFontWeight.normal),
                ("Bold", .normal, .bold),
                ("Italic", .italic, .normal),
                ("BoldItalic", .italic, .bold),
            ].compactMap { suffix, style, weight in
                bundled("\(prefix)-\(suffix)").map { CSSFontFace(file: $0, style: style, weight: .standard(weight)) }
            }
        }

        var list: [AnyHTMLFontFamilyDeclaration?] = [
            // Both variable: every weight from one file.
            declare(.newsreader, [bundled("Newsreader")].compactMap { $0 }.map {
                CSSFontFace(file: $0, style: .normal, weight: .variable(200 ... 800))
            }),
            declare(.literata, [
                bundled("Literata").map { CSSFontFace(file: $0, style: .normal, weight: .variable(200 ... 900)) },
                bundled("Literata-Italic").map { CSSFontFace(file: $0, style: .italic, weight: .variable(200 ... 900)) },
            ].compactMap { $0 }),
            declare(.atkinson, statics("AtkinsonHyperlegible")),
            declare(.courier, statics("CourierPrime")),
        ]
        for added in CustomFonts.all() {
            guard let file = FileURL(url: added.file) else { continue }
            list.append(declare(.custom(added.family), [CSSFontFace(file: file)]))
        }
        return list.compactMap { $0 }
    }
}

/// Fonts you added for reading: `.ttf` and `.otf` files copied into the
/// app's own folder, registered with the system for this run of the
/// app, and declared to the page by `ReaderFont.declarations()`.
enum CustomFonts {
    struct Added: Identifiable, Hashable {
        let file: URL
        let family: String
        let postScriptName: String
        var id: URL { file }
    }

    enum Problem: LocalizedError {
        case notAFont
        case alreadyAdded(String)

        var errorDescription: String? {
            switch self {
            case .notAFont: "That file isn’t a font Shelf can read. Try a .ttf or .otf file."
            case let .alreadyAdded(family): "\(family) is already one of your fonts."
            }
        }
    }

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("Fonts", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Read from the folder each time: a handful of files, and nothing
    /// to keep in step with it.
    static func all() -> [Added] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return files
            .filter { ["ttf", "otf"].contains($0.pathExtension.lowercased()) }
            .sorted { created($0) < created($1) }
            .compactMap(describe)
    }

    /// Makes the added fonts usable by name in the app's own views. The
    /// page does not need this: Readium serves it the files.
    static func registerAll() {
        let urls = all().map(\.file) as CFArray
        CTFontManagerRegisterFontURLs(urls, .process, false, nil)
    }

    /// Copies a picked file in, checks it is a font, and registers it.
    static func add(from picked: URL) throws -> Added {
        let scoped = picked.startAccessingSecurityScopedResource()
        defer { if scoped { picked.stopAccessingSecurityScopedResource() } }

        guard let found = describe(picked) else { throw Problem.notAFont }
        if all().contains(where: { $0.family == found.family }) { throw Problem.alreadyAdded(found.family) }

        let ext = picked.pathExtension.lowercased() == "otf" ? "otf" : "ttf"
        let destination = folder.appendingPathComponent("\(UUID().uuidString).\(ext)")
        try FileManager.default.copyItem(at: picked.resolvingSymlinksInPath(), to: destination)
        CTFontManagerRegisterFontURLs([destination] as CFArray, .process, false, nil)
        return describe(destination) ?? found
    }

    static func remove(_ font: Added) {
        CTFontManagerUnregisterFontURLs([font.file] as CFArray, .process, nil)
        try? FileManager.default.removeItem(at: font.file)
    }

    private static func describe(_ url: URL) -> Added? {
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              let first = descriptors.first else { return nil }
        let font = CTFontCreateWithFontDescriptor(first, 12, nil)
        let family = CTFontCopyFamilyName(font) as String
        return Added(file: url, family: family, postScriptName: CTFontCopyPostScriptName(font) as String)
    }

    private static func created(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
    }
}
