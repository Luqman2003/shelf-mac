import SwiftUI

/// A visit: the book opened at someone's comment, from Activity. Your own
/// place is left alone until Return.
extension BookReader {
    func beginVisit() async {
        guard isVisiting, let visit else { return }
        let anchor = visit.anchor
        if let page = anchor.page {
            pager.go(to: page)
        } else if let thread = threads.first(where: { $0.anchor.isSamePassage(as: anchor) }), let locator = placed[thread.id] {
            await controller.go(to: locator)
        } else if let publication, let locator = await PassageResolver.locate(anchor, in: publication) {
            await controller.go(to: locator)
        }
        focusComment = visit.commentID
        openPassage(anchor)
    }

    /// Back to where you were before the visit, and recording again.
    func endVisit() {
        discardingDraft {
            hidePanel()
            isVisiting = false
            let saved = (store.work(id: work.id) ?? work).progress
            if !isComic, let locator = savedLocator {
                progress = saved
                Task { await controller.go(to: locator) }
            } else {
                seek(to: saved)
            }
        }
    }

    /// "Ch. 4 · 38%": where Return goes.
    var returnLabel: String { placeName(at: (store.work(id: work.id) ?? work).progress) }

    func placeName(at progress: Double) -> String {
        let percent = "\(Int((progress * 100).rounded()))%"
        if isComic {
            if let order = work.seriesOrder {
                return "Ch. \(order.formatted(.number.precision(.fractionLength(0 ... 1)))) · \(percent)"
            }
            return percent
        }
        let chapter = ChapterMark.counted(chapterMarks).filter { $0.start <= progress + 0.0001 }.count
        return chapter > 0 ? "Ch. \(chapter) · \(percent)" : percent
    }
}
