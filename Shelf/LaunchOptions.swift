#if DEBUG
import SwiftUI

/// Launch arguments for looking at one screen, in debug builds only:
///
///     -openTab discover       opens on that tab
///     -windowSize 800x600     makes the window that size
///     -sampleBooks 5000       fills an empty library with generated books
///
/// Any setting can be given the same way: `-theme dark`, `-onboarded YES`.
enum LaunchOptions {
    static let openTab = value("openTab").flatMap(RootTab.init(rawValue:))
    static let sampleBooks = UserDefaults.standard.integer(forKey: "sampleBooks")

    static let windowSize: CGSize? = {
        let sides = value("windowSize")?.split(separator: "x").compactMap { Double($0) } ?? []
        return sides.count == 2 ? CGSize(width: sides[0], height: sides[1]) : nil
    }()

    static func value(_ name: String) -> String? {
        UserDefaults.standard.string(forKey: name)
    }
}

// MARK: - Sample books

extension LaunchOptions {
    /// Real titles with Project Gutenberg's covers first, then numbered
    /// ones, and one series. Some are being read and some are finished, so
    /// every part of the Library has something in it.
    @MainActor
    static func addSampleBooks(to store: LibraryStore) {
        guard sampleBooks > 0, store.works.isEmpty else { return }
        for index in (0 ..< sampleBooks).reversed() { store.add(sampleBook(index)) }
        for number in 1 ... 12 { store.add(sampleChapter(number)) }

        for (name, every) in [("Literature", 2), ("Gothic", 5), ("For the train", 7)] {
            let collection = store.addCollection(named: name)
            for (index, work) in store.works.prefix(60).enumerated() where index.isMultiple(of: every) {
                store.setItem("book-\(work.id)", in: collection.id, included: true)
            }
        }
    }

    private static func sampleBook(_ index: Int) -> Work {
        let sample = samples[index % samples.count]
        let isRepeat = index >= samples.count
        let progress = index < 6 ? 0.12 * Double(index + 1) : index.isMultiple(of: 9) ? 1 : 0
        return Work(
            title: isRepeat ? "\(sample.title), copy \(index)" : sample.title,
            author: sample.author,
            summary: sample.summary,
            coverURL: isRepeat ? nil : URL(string: "https://www.gutenberg.org/cache/epub/\(sample.number)/pg\(sample.number).cover.medium.jpg"),
            tags: [index.isMultiple(of: 2) ? "Classics" : "Adventure"],
            progress: progress,
            addedAt: Date(timeIntervalSinceNow: Double(-index) * 3600),
            lastOpenedAt: progress > 0 ? Date(timeIntervalSinceNow: Double(-index) * 60) : nil
        )
    }

    private static func sampleChapter(_ number: Int) -> Work {
        Work(
            kind: .comic,
            title: "Chapter \(number)",
            author: "Winsor McCay",
            seriesTitle: "Little Nemo in Slumberland",
            seriesOrder: Double(number),
            progress: number < 4 ? 1 : 0
        )
    }

    private struct Sample {
        let number: Int
        let title, author: String
        var summary: String?

        init(_ number: Int, _ title: String, _ author: String, _ summary: String? = nil) {
            self.number = number
            self.title = title
            self.author = author
            self.summary = summary
        }
    }

    private static let samples = [
        Sample(11, "Alice’s Adventures in Wonderland", "Lewis Carroll", "On a hot afternoon a girl follows a white rabbit down a hole and lands in a place where cakes change your size, cats leave their smiles behind and the rules move while you read them."),
        Sample(345, "Dracula", "Bram Stoker"),
        Sample(55, "The Wonderful Wizard of Oz", "L. Frank Baum"),
        Sample(145, "Middlemarch", "George Eliot"),
        Sample(2701, "Moby-Dick; or, The Whale", "Herman Melville"),
        Sample(84, "Frankenstein; or, the Modern Prometheus", "Mary Wollstonecraft Shelley"),
        Sample(1342, "Pride and Prejudice", "Jane Austen"),
        Sample(768, "Wuthering Heights", "Emily Brontë"),
        Sample(36, "The War of the Worlds", "H. G. Wells"),
        Sample(113, "The Secret Garden", "Frances Hodgson Burnett"),
        Sample(158, "Emma", "Jane Austen"),
        Sample(45, "Anne of Green Gables", "L. M. Montgomery"),
        Sample(215, "The Call of the Wild", "Jack London"),
        Sample(1497, "The Republic", "Plato"),
        Sample(2641, "A Room with a View", "E. M. Forster"),
        Sample(236, "The Jungle Book", "Rudyard Kipling"),
        Sample(219, "Heart of Darkness", "Joseph Conrad"),
        Sample(174, "The Picture of Dorian Gray", "Oscar Wilde"),
        Sample(1661, "The Adventures of Sherlock Holmes", "Arthur Conan Doyle"),
        Sample(120, "Treasure Island", "Robert Louis Stevenson"),
        Sample(64317, "The Great Gatsby", "F. Scott Fitzgerald"),
    ]
}
#endif
