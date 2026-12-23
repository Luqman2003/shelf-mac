/// What each chapter's page does for the reader: turns itself, says which
/// page of the chapter is showing, and keeps your place when it is laid out
/// again.
///
/// Readium only knows how far through a chapter you are. Make the window
/// wider and that lands on another page, a little further off each time. So
/// the page remembers the first word showing, and goes back to it whenever
/// its layout changes: a new width, text size, font, or one page for two.
enum PageScript {
    /// The name its messages arrive under.
    static let messages = "shelfPage"

    /// What the page says about itself.
    struct Report: Equatable {
        /// The chapter's file.
        let href: String
        /// The page showing and how many there are, from 0. Nil when the
        /// chapter scrolls.
        let page: Int?
        let pages: Int?
        /// How many times you have gone elsewhere in the chapter. The same
        /// after the page is laid out anew.
        let moves: Int
        /// How far down the chapter is scrolled, 0 to 1.
        let fraction: Double
        let hasSelection: Bool

        init?(_ body: Any) {
            guard let body = body as? [String: Any], let href = body["href"] as? String else { return nil }
            self.href = href
            // A book's own scripts can send these too, so no number is
            // taken that the reader could not count with.
            let pages = (body["pages"] as? Int).map { min(max($0, 1), 1_000_000) }
            self.pages = pages
            page = (body["page"] as? Int).map { min(max($0, 0), (pages ?? 1) - 1) }
            moves = body["moves"] as? Int ?? 0
            let fraction = body["fraction"] as? Double ?? 0
            self.fraction = fraction.isFinite ? min(max(fraction, 0), 1) : 0
            hasSelection = body["hasSelection"] as? Bool ?? false
        }
    }

    static let source = #"""
    (function () {
      var root = document.documentElement;
      if (window.shelfPage || !document.body) return;

      // The first word showing, and how far down the page it was.
      var place = null, placeTop = 0;
      // How many times you have gone elsewhere in the chapter.
      var moves = 0;
      var layout = "", offset = 0, target = null, timer = null, isReading = false;
      // When the page was last laid out anew. Readium goes on moving it for a
      // moment after that, to where it reckons you were.
      var laidOutAt = 0;

      function scrolls() { return root.style.getPropertyValue("--USER__view").trim() === "readium-scroll-on"; }
      function isRTL() { return getComputedStyle(root).direction === "rtl"; }
      function width() { return window.innerWidth; }
      function pageCount() { return Math.max(1, Math.round(root.scrollWidth / width())); }
      function pageNow() { return Math.min(Math.round(Math.abs(window.scrollX) / width()), pageCount() - 1); }
      function offsetNow() { return scrolls() ? window.scrollY : window.scrollX; }
      // Without the height while scrolling: it moves no words then, and the
      // system changes it at the foot of a chapter.
      function layoutNow() {
        return [width(), scrolls() ? 0 : window.innerHeight, root.scrollWidth, root.scrollHeight].join();
      }

      function show(page, animated) {
        window.scrollTo({ left: (isRTL() ? -1 : 1) * page * width(), behavior: animated ? "smooth" : "instant" });
      }

      function isBeforePage(box) {
        if (scrolls()) return box.bottom <= 0;
        return isRTL() ? box.left >= width() - 1 : box.right <= 1;
      }

      function boxAt(node, index) {
        var range = document.createRange();
        range.setStart(node, index);
        range.setEnd(node, Math.min(index + 1, node.length));
        return range.getBoundingClientRect();
      }

      function firstWord() {
        var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT), node;
        while ((node = walker.nextNode())) {
          if (!/\S/.test(node.data)) continue;
          var all = document.createRange();
          all.selectNodeContents(node);
          var boxes = all.getClientRects();
          if (!boxes.length || isBeforePage(boxes[boxes.length - 1])) continue;
          var low = 0, high = node.length - 1;
          while (low < high) {
            var middle = (low + high) >> 1;
            if (isBeforePage(boxAt(node, middle))) low = middle + 1; else high = middle;
          }
          var range = document.createRange();
          range.setStart(node, low);
          range.setEnd(node, Math.min(low + 1, node.length));
          return range;
        }
        return null;
      }

      function remember(range) {
        place = range;
        if (place) placeTop = place.getBoundingClientRect().top;
      }

      function returnToPlace() {
        var box = place.getBoundingClientRect();
        if (!box.width && !box.height) return;
        if (scrolls()) {
          window.scrollBy({ top: box.top - placeTop, behavior: "instant" });
        } else {
          var x = window.scrollX + (isRTL() ? width() - box.right : box.left);
          show(Math.max(0, Math.floor((isRTL() ? x - 2 * window.scrollX : x) / width() + 0.001)), false);
        }
      }

      function settle() {
        var hasTurned = target !== null;
        target = null;
        if (layoutNow() !== layout) laidOutAt = Date.now();
        var isSettling = !hasTurned && Date.now() - laidOutAt < 800;
        if (isReading && (layoutNow() !== layout || offsetNow() !== offset || !place)) {
          if (place && isSettling) {
            returnToPlace();
          } else {
            remember(firstWord());
            moves += 1;
          }
        }
        layout = layoutNow();
        offset = offsetNow();
        report();
      }

      function settleSoon() {
        clearTimeout(timer);
        timer = setTimeout(settle, 120);
      }

      function report() {
        var link = window.readium && readium.link;
        if (!link) return;
        var room = root.scrollHeight - window.innerHeight;
        webkit.messageHandlers.shelfPage.postMessage({
          href: link.href,
          page: scrolls() ? null : (target === null ? pageNow() : target),
          pages: scrolls() ? null : pageCount(),
          fraction: room > 0 ? Math.min(Math.max(window.scrollY / room, 0), 1) : 0,
          moves: moves,
          hasSelection: hasSelection()
        });
      }

      function hasSelection() {
        var selection = window.getSelection();
        return !!selection && !selection.isCollapsed && /\S/.test(selection.toString());
      }

      window.shelfPage = {
        // Your place is kept from here on. Not before Readium has gone to
        // the page the book opens at, or that page would be taken as moved.
        read: function () {
          if (!isReading) {
            isReading = true;
            remember(firstWord());
            layout = layoutNow();
            offset = offsetNow();
          }
          report();
        },
        // Turns a page, or scrolls most of a screen. False at the chapter's end.
        turn: function (step, animated) {
          if (scrolls()) return this.scroll(step * (window.innerHeight - 168) * 0.9, animated);
          var next = (target === null ? pageNow() : target) + step;
          if (next < 0 || next >= pageCount()) return false;
          target = next;
          show(next, animated);
          report();
          settleSoon();
          return true;
        },
        scroll: function (distance, animated) {
          var before = window.scrollY, room = root.scrollHeight - window.innerHeight;
          if (distance > 0 ? before >= room - 2 : before <= 2) return false;
          window.scrollBy({ top: distance, behavior: animated ? "smooth" : "instant" });
          return true;
        },
        // The marks whose words are on the page now.
        marksShowing: function (group) {
          return marks(group).filter(function (mark) {
            return Array.from(mark.range.getClientRects()).some(function (box) {
              return box.width > 0 && box.right > 1 && box.left < width() - 1 && box.bottom > 1 && box.top < window.innerHeight - 1;
            });
          }).map(function (mark) { return mark.decoration.id; });
        },
        // Keeps a marked passage on the page, rather than the first word,
        // when the comments panel takes some of the page's room.
        hold: function (group, id) {
          var mark = marks(group).filter(function (mark) { return mark.decoration.id === id; })[0];
          if (!mark) return false;
          var start = mark.range.cloneRange();
          start.collapse(true);
          start.setEnd(start.startContainer, Math.min(start.startOffset + 1, start.startContainer.length || 0));
          remember(start);
          return true;
        }
      };

      // Readium can draw a mark twice, when it is given marks for a chapter
      // that is still loading, and then only ever takes one of them away.
      var decorations = window.readium && readium.getDecorations;
      if (decorations) readium.getDecorations = function (name) {
        var group = decorations(name);
        if (!group.addOnce) {
          group.addOnce = group.add;
          group.add = function (mark) {
            group.remove(mark.id);
            group.addOnce(mark);
          };
        }
        return group;
      };

      function marks(group) {
        var found = window.readium && readium.getDecorations(group);
        return found ? found.items : [];
      }

      window.addEventListener("scroll", settleSoon);
      new ResizeObserver(function () {
        // After Readium's own answer to the same change, which only finds
        // the nearest page.
        requestAnimationFrame(function () { requestAnimationFrame(settle); });
      }).observe(document.body);

      document.addEventListener("selectionchange", function () { if (!hasSelection()) report(); });
      document.addEventListener("mouseup", function () { setTimeout(report, 80); });

      // The hand, over words someone has commented on.
      document.addEventListener("mousemove", function (event) {
        var isOver = marks("club").some(function (mark) {
          return Array.from(mark.range.getClientRects()).some(function (box) {
            return event.clientX >= box.left && event.clientX <= box.right && event.clientY >= box.top && event.clientY <= box.bottom;
          });
        });
        document.body.style.cursor = isOver ? "pointer" : "";
      });
    })();
    """#
}
