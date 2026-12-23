import SwiftUI

/// Turning pages: the keys, the clicks and the swipes, which all come to
/// `turn`.
extension BookReader {
    func turn(_ way: ReadingWay) {
        let isFresh = turns.isFresh()
        if let end {
            if end.way != way {
                withAnimation(fade) { self.end = nil }
            } else if isFresh {
                openNeighbor(way)
            }
            return
        }
        bars.turnedPage()
        turns.add {
            let hasTurned = isComic ? pager.turn(way) : await controller.turn(way)
            if !hasTurned { showEnd(way) }
        }
    }

    private func scroll(_ way: ReadingWay) {
        let distance: CGFloat = way == .forward ? 80 : -80
        if isComic {
            _ = pager.scroll(by: distance)
        } else {
            Task { await controller.scroll(by: distance) }
        }
    }

    var fade: Animation { .easeOut(duration: 0.2) }

    // MARK: Pointer and trackpad

    var gestures: PageGestures {
        PageGestures(
            swipes: scrolls ? .scroll : .turn(turnsSideways ? .horizontal : .vertical),
            wayAtEdge: { point in side(at: point).flatMap(way(toward:)) },
            turn: { turn($0) },
            swipe: { swiped($0) },
            click: { clicked() }
        )
    }

    private func swiped(_ direction: PageSwipes.Direction) {
        if scrolls {
            // The page itself scrolls. Only one that starts at the end of
            // the chapter has nowhere left to go.
            if direction == .up, isAtEnd(.forward) { turn(.forward) }
            if direction == .down, isAtEnd(.back) { turn(.back) }
            return
        }
        switch direction {
        case .left where turnsSideways: turn(ReadingWay(toward: .trailing, rightToLeft: isRightToLeft))
        case .right where turnsSideways: turn(ReadingWay(toward: .leading, rightToLeft: isRightToLeft))
        case .up where !turnsSideways: turn(.forward)
        case .down where !turnsSideways: turn(.back)
        default: break
        }
    }

    private func isAtEnd(_ way: ReadingWay) -> Bool {
        if isComic { return way == .forward ? pager.scrolled.isAtBottom : pager.scrolled.isAtTop }
        guard let report else { return false }
        return way == .forward ? report.fraction > 0.999 : report.fraction < 0.001
    }

    private func clicked() {
        if card != nil {
            closeCard()
        } else if end != nil {
            withAnimation(fade) { end = nil }
        } else {
            withAnimation(fade) { bars.clicked() }
        }
    }

    func pointerMoved(_ hover: HoverPhase) {
        guard case let .active(point) = hover else {
            hoveredEdge = nil
            return
        }
        let edge = side(at: point)
        if hoveredEdge != edge { hoveredEdge = edge }
        bars.pointerMoved(toY: point.y, in: area.height)
    }

    private func side(at point: CGPoint) -> HorizontalEdge? {
        guard turnsSideways, end == nil else { return nil }
        if point.x < layout.turnWidth { return .leading }
        return point.x > area.width - layout.turnWidth ? .trailing : nil
    }

    /// The way a side turns to, unless there is nothing there.
    private func way(toward side: HorizontalEdge) -> ReadingWay? {
        let way = ReadingWay(toward: side, rightToLeft: isRightToLeft)
        return hasPage(way) ? way : nil
    }

    /// Whether there is anything that way: a page, or a chapter after it.
    func hasPage(_ way: ReadingWay) -> Bool {
        if neighbor(way) != nil { return true }
        if isComic {
            return pager.spreads.spreads.indices.contains(pager.spread + (way == .forward ? 1 : -1))
        }
        guard let report, let order = publication?.readingOrder else { return publication != nil }
        return way == .forward
            ? report.href != order.last?.href || (report.page ?? 0) + 1 < (report.pages ?? 1)
            : report.href != order.first?.href || (report.page ?? 0) > 0
    }

    // MARK: Keys

    /// Plain keys. They are not in the menu bar, which would take them from a
    /// text field.
    var keys: some View {
        HeldKeys(isActive: keysAreFree, keys: pageKeys)
            .onEscape(perform: escape)
    }

    /// The page has the plain keys unless something over it does.
    private var keysAreFree: Bool {
        !isBarFocused && !isSelecting && card != .chapters && !asksForLook
    }

    private var pageKeys: [HeldKey] {
        guard canRead else { return [] }
        let sideways = [
            HeldKey(input: UIKeyCommand.inputRightArrow) { turn(ReadingWay(toward: .trailing, rightToLeft: isRightToLeft)) },
            HeldKey(input: UIKeyCommand.inputLeftArrow) { turn(ReadingWay(toward: .leading, rightToLeft: isRightToLeft)) },
            HeldKey(input: " ") { turn(.forward) },
            HeldKey(input: " ", modifiers: .shift) { turn(.back) },
            HeldKey(input: UIKeyCommand.inputPageDown) { turn(.forward) },
            HeldKey(input: UIKeyCommand.inputPageUp) { turn(.back) },
        ]
        guard !turnsSideways else { return sideways }
        return sideways + [
            HeldKey(input: UIKeyCommand.inputDownArrow) { scrolls ? scroll(.forward) : turn(.forward) },
            HeldKey(input: UIKeyCommand.inputUpArrow) { scrolls ? scroll(.back) : turn(.back) },
        ]
    }

    /// Esc closes whatever is on top. The book itself is closed by ⌘[ or ⌘W.
    private func escape() {
        if card != nil {
            closeCard()
        } else if end != nil {
            withAnimation(fade) { end = nil }
        } else if draft.replying != nil {
            draft.replying = nil
        } else if isPanelOpen {
            closeComments()
        } else if isSelecting {
            controller.clearSelection()
        }
    }
}

/// The Book and View menus while a book is open.
struct ReaderCommands: ViewModifier {
    let reader: BookReader

    func body(content: Content) -> some View {
        content
            .modifier(Moving(reader: reader))
            .modifier(Talking(reader: reader))
            .menuCommand(.back, title: reader.visit != nil && reader.isVisiting ? "Back to Activity" : "Close Book") { reader.close() }
            .menuCommand(.close, title: "Close Book") { reader.close() }
            .menuCommand(.chapters, isEnabled: reader.hasChapters && !reader.tour) { reader.toggle(.chapters) }
            .menuCommand(.readingOptions, isEnabled: reader.canRead) { reader.toggle(.options) }
            .menuCommand(.markFinished, isEnabled: reader.canRead) { reader.markFinished() }
    }

    private struct Moving: ViewModifier {
        let reader: BookReader

        func body(content: Content) -> some View {
            content
                .menuCommand(.nextPage, isEnabled: reader.canRead) { reader.turn(.forward) }
                .menuCommand(.previousPage, isEnabled: reader.canRead) { reader.turn(.back) }
                .menuCommand(.nextChapter, isEnabled: reader.hasChapter(.forward)) { reader.openChapter(.forward) }
                .menuCommand(.previousChapter, isEnabled: reader.hasChapter(.back)) { reader.openChapter(.back) }
                .menuCommand(.biggerText, title: reader.isComic ? "Zoom In" : nil, isEnabled: reader.canRead) { reader.resize(larger: true) }
                .menuCommand(.smallerText, title: reader.isComic ? "Zoom Out" : nil, isEnabled: reader.canRead) { reader.resize(larger: false) }
                .menuCommand(.actualSize, isEnabled: reader.canRead) { reader.resetSize() }
        }
    }

    private struct Talking: ViewModifier {
        let reader: BookReader

        func body(content: Content) -> some View {
            let canComment = !reader.groups.isEmpty && !reader.tour
            content
                .menuCommand(.comments, isEnabled: canComment) { reader.toggleComments() }
                .menuCommand(.commentOnSelection, title: reader.selectionBox == nil ? "Comment on This Page" : nil, isEnabled: canComment) {
                    reader.commentOnSelection()
                }
                .menuCommand(.nextComment, isEnabled: reader.tour) { reader.goToStop(reader.tourIndex + 1) }
                .menuCommand(.previousComment, isEnabled: reader.tour) { reader.goToStop(reader.tourIndex - 1) }
        }
    }
}

extension BookReader {
    /// Whether there is a book on screen to read, not a tour or an error.
    var canRead: Bool { !tour && error == nil && (publication != nil || isComic) }

    /// Text size in a book, zoom in a comic.
    func resize(larger: Bool) {
        if isComic {
            pager.zoom.zoom(larger: larger)
        } else if let next = ReaderSettings.sizeStep(from: fontSize, larger: larger) {
            fontSize = next
        }
    }

    func resetSize() {
        if isComic { pager.zoom.reset() } else { fontSize = ReaderSettings.defaultFontSize }
    }

    func markFinished() {
        progress = 1
        store.setFinished(true, for: [work.id])
        close()
    }

    /// Leaves the book, asking first about a comment being written.
    func close() {
        discardingDraft { dismiss() }
    }
}
