import Foundation
import Testing
@testable import Shelf

/// Gutenberg's list entries rewritten into books (`Gutenberg.books`).
struct GutenbergTests {
    /// The icons Gutenberg puts on list entries, copied from its feed
    /// on 17 December 2026: a book's, and an audiobook's.
    static let bookIcon = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABYAAAAWCAYAAADEtGw7AAAABGdBTUEAAK/INwWK6QAAABl0RVh0U29mdHdhcmUAQWRvYmUgSW1hZ2VSZWFkeXHJZTwAAATbSURBVHjaYvz//z8DDDBZzGVg/POP4R8LKwMrEyMDI8M/BmZODgZGRkaG/x+/Mvzj4tBW15YvenNz14dn+5rrGVi4v4A1/vkKNwNmHkAAMTHgAoxA/Pcfw+9ffxl+ffttpGmpPLe8zPHQ3Ik2SY6WCsEMTOLKDGrxDAwcIli1AwQQC3Yz/zP8/vqLhZmH01xLTzol0E871NZIjJuFGeii3wwM8kpqogyKPhEMUuZGDPfXbgZqeYNuBkAAMSIHBaPZHAaG70CdnBy2+paq+YF+mp7W+sJcbEDXf/7OwPDzDwMDOxsDw8N77/5ffv6LcduND38edQfmMny+MQM9KAACCMXFTGysLpqWmgWhflouFvqC7BxAAz8Bg+/DXwaGf0D1QIrh2w+g73l5GD2YnjN8/cHBsphHwRRo8BxQSCObBRBAKAbrOBv0VqTq60mwAw0DGvgRaNLf/xAMjFMIDVT3j4mZ4eXn/wyKYkCF4hpKDM93CAGFXyGbBRBAKJH38/Wrqx8+MzC8/vKf4RswRL4DTfkGxF+B+PtfCAaJf2NgZvjLysmgIsDAwCOvq8bAwCKHHsYAAYRi8OtLBy4+evsPaAAjxBCoYT+gFoANBVkCdP2Xf8wMwix/GGQUZEQZGLgU0Q0GCCAUgz8/u3X59bufv3/8gxgCMhAUl9+ghoMs+Qk1+PlvVmDK+cmgqirFysApr4puMEAAoRj8+6/CvWf37zz79h9i2DeoS78j0yDxX8DgYWYHWsTMoCnFw8AgpKQO1M6JbBZAAKFmkK8Pnz+5fffWB1DS+gc17C/EwO9/US35CYzAp58ZGVRFmBlYpTU0gbpFkY0CCCBUg/8xfXz/9M3NL5//gb0LC+dvSIbCMQMrw6NvbAzSPCwMfHLK0gwMzDLIRgEEEKrBvx8zfHp2+8LPr98YfvxFM+gPwiJQuP8EpvEXwHBmATpAWkFJCORsZKMAAgjFYHbdUIav/8Wvv37x9s2Pv0jB8AfhcpgFP4Hx8PIPC8O7zz8ZdOUEOBi4ZbWRzQMIINR0/Og8w9/7px5+fP7yHYj/Bcm1P35DXApm/4GmDk4uhpdfGRl05YEJWlARFIECMLMAAgg1KF6dAhYnJ149v//w4T+gq76AkhxS6gCxf4KSJdC1z7/+Z3jy6S/DpYc/GLSkuRlYJZWVkMMZIIBQSzcJO2A4//795N6T8+Y//rj+Anr1HyMoToFZmRWYaICp5dPbrwys798xaLB8ZLAS+cpgpczB8PQXKwOXtLL4RyY+UA68BDIKIIBYMFI1MxPD92cPr/76AiwsePkZ3nwClhkffzD8e3CPQZflHYOr0B8GIWFgscrCxXDlIyvDqk0fGW7dvc3w9fa5TwyMP+HmAQQQC0bxDKw5fvxkvHjp0pPf//nfsTI8ecQQf3gag+KzEwybg5sYdn2Q+n/3/osv3x7ffM3w8todhne3bjF8fXCJ4f/XG0ADrsJMAggg1PJY1BlUoAIZjCyMMvozedUM4gRZmBmXXahjkPhwj9nhq/aRxz+/bmD49foBw7+v94BaHgPxB+QiE2YeQACBGTCM6ngObgY+BXc+NuHUM+JMVx/LMvy3ZWCYC0qVDHgAzCyAAGLBXecxf2X48W7nn1+fmCa9Y/j3nJHB4QIDwyFobUgQAAQYACmANJDUx0lSAAAAAElFTkSuQmCC"
    static let audioIcon = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABYAAAAWCAYAAADEtGw7AAAABGdBTUEAAK/INwWK6QAAAAZiS0dEAP8A/wD/oL2nkwAAAAlwSFlzAAAASAAAAEgARslrPgAABNtJREFUeNq1lUtsXFcZx3/n3HMfc+dhz9gZ221tx00ndjMpad00pkJASUBJhITaRm0WrYooRQJVapUNRSKqWFRiw2vRIIEEEhISDwkFdQGqgkhoQlqJGpOkSWgaT1rnMZ5x/Zj33Ln3nsPCuCBV1Gz6rc7R9z+/xf97HGGM4eMIValUmJub21xpJcAfB+QkuhvSuVHCRGD0h6TDw8Nw/PjxzaHShYmvYk9/7+kDX365sW3/yyuk7/4syPW8bWNNFbESaQAOHz68kflIKgwfRPrje780bR3bWyR15NBwNjn6hZfwPEcVdqDG7hR23+DUyPQXpe1lNl5tErk9kCpMfv3w7l9u7W94tq0YzjnMTO94ADdXcAZGxkbGHzSelfQ8P/f85CefQrn+JuDkNui/d3BssvirR/aOjSTciLGxPFJKPrVryMUbud9Vya0pO3doKLXtnJLOeC63/aGtUwc/AuwMQu6BRDI//pNvvfD4feWFKyhbopRFJpOkMJ5G4e9ibfWvtuUevC09NWpL5xdKqKP96dH/AbZ8yO2WKj30nQPPPPPIyIDHe+9eQwgBgO8nGMr5+InMaLh4I1bSftW3M0/nErdfEkLmbelu/y+wXAe6Q9C/C+nlvrLnyWePNNWgWFszlG/d/EBp24qU75BI+gNhuyYd4Z2VQn0+4+ZDIcQ5KeTnJJa34SVkpyWZuzPYfY/tePQbP+y7o2CfvgD9Cc3qSpPLl+fRWmNZFo6j8D07HYddyzJiRQhpp5zcsEBeAVlUSNfCHXjY3bLt06nxXTMDEzt3Tt6zM5UfHeO1y5DPQdqDQmEH0/dNMTt7lomJCUDgKhxjtFCoQCAajvIHLWEvAZMKHT/4mW//+rdbRiekBWgNrgVvlyHfD5YEAfR6MdlsnkqlCrDutw43xk4DoUDYCLqApUA79477XI+gp0EIMAay6fWzEBAZaDRbzM//x2etNUHQ7AohNEJYgK9N3DbGpIGeIu7dLCarcSscko3e+kLSsSbhWsD6vRWCNoarV0uk0ymMgTCMaTfXVqW041jolDHG70aNsjbhbcAtCZSunDu31Cd79JpdgnqHVrVO1AkI2wG9ZpflhqbRanL+/GlmZmbQWtNstenWl8u2lzIh4e2GeKkevF8zxhQN+k2FIPzj73938qnC/ifeuFhDhzFBq0vmjgEkhjjSvOelcdM+948VcV2HKIqpLq3Sbi6/428Zohd39ke695tadzHt231TWsenFCbm0t9e/f6Pvvlofq0Rx1pHba2jtpW9666BwhN7PJ2Uf1/OUhy9E9m7BkAQBMyX3tWh7vzDGhlNRTos1oOlI7Wgus9T6ZO9uL2swEDcnVucP3Pg33UxgIlW5vxbN08/b2UffuH9C/f0feLobky1tO55s8Obs7PLOPKt2JYP9eLODxZq53u+nT0UxsHR8uLcxkibjZbRH1QM2nQXvxuXf7qvXjv2+uVrq6YbOdTrLZZXa7xx9i9nMLoSRK0TK91b/1zrVvaFuvezhdKfry9ee/3/2cd6lvalfX/6+ddefKu01i6XVzlx4kS7urhwjKAbBfOXgqWLpwjizul65Z3Xrl/4A8ZolJQS13U3o3eiVvWlk6/8+MzCxe3PlUpXX3Ec+xQAjRoohazcaDWrFRzHxrZtxMf1mf4LoBYNvnh+5S0AAAAZdEVYdFNvZnR3YXJlAEFkb2JlIEltYWdlUmVhZHlxyWU8AAAAAElFTkSuQmCC"

    private func entry(_ path: String, title: String, text: String?, icon: String) -> OPDSEntry {
        OPDSEntry(
            id: "https://www.gutenberg.org\(path)",
            title: title,
            summary: text,
            links: [
                OPDSLink(rel: "subsection", type: "application/atom+xml;profile=opds-catalog", href: URL(string: "https://www.gutenberg.org\(path)")!),
                OPDSLink(rel: "http://opds-spec.org/image/thumbnail", type: "image/png", href: URL(string: icon)!),
            ]
        )
    }

    private func feed(_ entries: [OPDSEntry]) -> OPDSFeed {
        var feed = OPDSFeed(title: "Popular")
        feed.entries = entries
        return feed
    }

    @Test func aBookEntryBecomesTheBook() throws {
        let books = Gutenberg.books(in: feed([entry("/ebooks/345.opds", title: "Dracula", text: "Bram Stoker", icon: Self.bookIcon)]))
        let dracula = try #require(books.publications.first)
        #expect(dracula.author == "Bram Stoker")
        #expect(dracula.summary == nil)
        #expect(dracula.acquisitionLink?.href.absoluteString == "https://www.gutenberg.org/ebooks/345.epub3.images")
        #expect(dracula.acquisitionLink?.isEPUB == true)
        #expect(dracula.artworkURL?.absoluteString == "https://www.gutenberg.org/cache/epub/345/pg345.cover.medium.jpg")
    }

    /// With no author, the list shows the download count instead.
    @Test func aDownloadCountIsNotAnAuthor() throws {
        let books = Gutenberg.books(in: feed([entry("/ebooks/10.opds", title: "The Bible", text: "462 downloads", icon: Self.bookIcon)]))
        #expect(try #require(books.publications.first).author == nil)
    }

    @Test func audiobooksAndNoResultsAreDropped() {
        let books = Gutenberg.books(in: feed([
            entry("/ebooks/19797.opds", title: "Dracula", text: "Bram Stoker", icon: Self.audioIcon),
            entry("/ebooks.opds/", title: "No records found.", text: nil, icon: Self.bookIcon),
        ]))
        #expect(books.entries.isEmpty)
    }

    @Test func subjectLinksStayFolders() {
        let books = Gutenberg.books(in: feed([entry("/ebooks/subjects/search.opds/?query=dracula", title: "Subjects", text: nil, icon: Self.audioIcon)]))
        #expect(books.navigation.map(\.title) == ["Subjects"])
    }

    @Test func theBuiltInSourceDoesNotCountAsSetUp() {
        let gutenberg = CatalogSource(name: Gutenberg.name, rootURL: Gutenberg.root)
        let own = CatalogSource(name: "Home", rootURL: URL(string: "https://books.example/opds")!)
        #expect(Gutenberg.isUntouched(sources: [gutenberg], works: []))
        #expect(Gutenberg.isUntouched(sources: [], works: []))
        #expect(!Gutenberg.isUntouched(sources: [gutenberg, own], works: []))
    }

    @Test func onlyGutenbergIsRewritten() {
        #expect(Gutenberg.serves(URL(string: "https://www.gutenberg.org/ebooks.opds/")!))
        #expect(Gutenberg.serves(URL(string: "https://m.gutenberg.org/ebooks.opds/")!))
        #expect(!Gutenberg.serves(URL(string: "https://notgutenberg.org/opds")!))
        #expect(!Gutenberg.serves(URL(string: "https://box.example/opds")!))
    }

    @Test func bookNumbers() {
        #expect(Gutenberg.number(in: URL(string: "https://www.gutenberg.org/ebooks/1342.opds")!) == 1342)
        #expect(Gutenberg.number(in: URL(string: "https://www.gutenberg.org/ebooks/subjects/search.opds/")!) == nil)
        #expect(Gutenberg.number(in: URL(string: "https://example.com/ebooks/1342.opds")!) == nil)
    }
}

/// When the way to the server setup page shows (`ServerGuideCard.shows`).
struct ServerGuideTests {
    private let gutenberg = CatalogSource(name: Gutenberg.name, rootURL: Gutenberg.root)
    private let own = CatalogSource(name: "Home", rootURL: URL(string: "https://books.example.com/opds")!)

    @Test func showsWhileGutenbergIsAllThereIs() {
        #expect(ServerGuideCard.shows(sources: [gutenberg], waiting: false, closed: false))
        #expect(!ServerGuideCard.shows(sources: [gutenberg], waiting: false, closed: true))
    }

    @Test func alwaysShowsWithNoServers() {
        #expect(ServerGuideCard.shows(sources: [], waiting: false, closed: false))
        #expect(ServerGuideCard.shows(sources: [], waiting: false, closed: true))
    }

    @Test func goesOnceThereIsAServer() {
        #expect(!ServerGuideCard.shows(sources: [gutenberg, own], waiting: false, closed: false))
        #expect(!ServerGuideCard.shows(sources: [own], waiting: false, closed: false))
        #expect(!ServerGuideCard.shows(sources: [gutenberg], waiting: true, closed: false))
        #expect(!ServerGuideCard.shows(sources: [], waiting: true, closed: false))
    }
}
