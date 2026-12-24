# Shelf for Mac

A reading app for a library you keep yourself. It opens EPUB books and CBZ
comics from your own server or your Mac, and starts with the free classics of
Project Gutenberg. It goes with
[Shelf for iPhone](https://apps.apple.com/app/id6846961731): sign in to both
with the same Apple account and your library, servers, profile and groups
follow you.

![Shelf for Mac, showing the Discover page](docs/screenshot.png)

## Install

Needs macOS 26 or later.

1. Download `Shelf.zip` from the
   [latest release](https://github.com/Luqman2003/shelf-mac/releases/latest).
2. Open it, then drag Shelf into your Applications folder.

New versions are on the same page. The app does not update itself yet.

## Your own server

[Shelf Server](https://github.com/Luqman2003/shelf-server) serves your books,
hosts reading groups and keeps your place in a book between devices.
[Set one up](https://luqman2003.github.io/shelf-server/setup). Any server that
speaks OPDS, such as Calibre-Web, Kavita or Komga, works for the books alone.

## Privacy

No ads, no tracking, no analytics. The
[privacy policy](https://luqman2003.github.io/shelf-server/privacy) says what
goes where.

## Build from source

Needs Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
xcodegen generate && open Shelf.xcodeproj
```

It runs with no Apple account. A copy you build yourself leaves out iCloud,
which only the signed release has.

```bash
xcodebuild test -project Shelf.xcodeproj -scheme Shelf -destination 'platform=macOS,variant=Mac Catalyst'
```

It is a Mac Catalyst app, and shows books with the
[Readium Swift toolkit](https://github.com/readium/swift-toolkit).
`docs/design` says how it should look and behave.

## License

[MIT](LICENSE). The libraries it uses are listed in
[ThirdPartyLicenses.txt](Shelf/ThirdPartyLicenses.txt), and the fonts have
[licenses of their own](Shelf/Fonts/Licenses).
