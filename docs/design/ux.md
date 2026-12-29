# Shelf for Mac: how it works

The iPhone app is the reference. Where this file is silent, the Mac does what
the iPhone does. Looks, sizes and glass are in `ui.md`; this file decides
behavior.

**Must** is the first version. **Later** is not started until every must is done.
**[check]** marks something Catalyst may not allow. It has not been tried here;
the fallback beside it is part of the spec.

Every size here is in points at the Mac's own scale (Mac idiom, 1 pt = 1 pt).

Mac Catalyst has no alternate icons and no mail sheet, so the chosen app icon is
drawn in the Dock instead (S4), and feedback goes by mailto link (S16).

## 1. The window

| Subject | Decision | |
|---|---|---|
| Windows | One. No New Window command. A book does not get its own window. | must |
| Shell | A sidebar on the left, 204 wide: Library, Discover, Groups, Settings, and at its foot Profile, with your photo and name. The row of the open tab goes back to its first page. | must |
| Hidden sidebar | The button, View › Hide Sidebar or ⌃⌘S hides it, and the same bring it back. While it is hidden, the pointer on the button brings it up over the page, which does not move; it goes when the pointer has left both for a quarter of a second. | must |
| New version | Downloaded quietly, then "New version available" above Profile with **Update and restart**. Left alone, it goes in when Shelf quits. Shelf › Check for Updates… asks at once; Settings › About turns it off. Not in a copy you build yourself. | must |
| Groups tab | Hidden when "Read with groups" is off, as on iPhone. Carries the unread count. | must |
| Title bar | Holds the traffic lights and, beside them, the button that hides the sidebar. The window title is hidden; it stays "Shelf" for Mission Control and the Window menu. Screens keep their own large title. | must |
| Pushed pages | Book, series, group, activity and server pages open in place inside their tab. Tabs stay visible. Round Back at top left. | must |
| Tab memory | Each tab keeps its own path while the app runs. Clicking the selected tab goes to its first page, then to the top. Settings goes back to its first page after two minutes away, as on iPhone. | must |
| Reader | Covers the whole window, tabs included. Glass Back sits clear of the traffic lights. In full screen the traffic lights go and Back stays where it was. | must |
| First size | 1200 × 820 | must |
| Smallest size | 940 × 600, which leaves a screen 736 beside the sidebar | must |
| Closing | Closing the window does not quit. The Dock icon opens it again on the same tab. [check] If the system cannot reopen it, closing the window quits. | must |
| Relaunch | Window size and position, the tab that was open, and whether the sidebar was hidden. | must |
| Relaunch in a book | Opens the Library, as the iPhone does. The book is at the front of Reading now. | must |
| Reopen the last book and page path | | later |

### Width

| Window | Library, Discover, Groups | Book page | Reader |
|---|---|---|---|
| 800–999 | More or fewer covers fit; covers keep their size | One column | One page |
| 1000–1099 | Same | Two columns: cover and buttons, then details and chapters | One page |
| 1100 and up | Same; content stops at the width in `ui.md` and centers | Two columns | Two pages, when "Two pages side by side" is on |

Resizing never loses the page, the scroll position, an open panel or typed text.
Reader widths are the page area: the window less an open comments panel.

### Sheets, cards and dialogs

| iPhone | Mac | Closes with |
|---|---|---|
| Bottom sheet with a short task | Centered card, 480 wide, no grabber | Esc, ×, click outside |
| The same with something typed or chosen | Same card | Cancel or × only. Esc and outside clicks do nothing, so nothing is lost |
| Dialog | Centered, 360 wide | Esc is Cancel. Return is the main button, but never a destructive one |
| Dropdown, ··· menu, Sort & filter | Opens at its button | Esc, click outside, choosing |
| Full-screen flow (Welcome, Join, Start, review editor) | A page whose content is a 480-wide centered column | Back or Cancel |
| Reader panels | See section 4 | Esc, ×, or the button that opened it |

One Esc closes one thing, the topmost. With nothing open Esc does nothing.

## 2. Parity

**Keep**: same behavior, only laid out for the window. **Adapt**: the way you do
it changes. **Drop**: not on the Mac.

### App

| # | iPhone | On the Mac | What changes | | |
|---|---|---|---|---|---|
| A1 | Five tabs, Groups optional, unread count | Sidebar | ⌘1–5, View menu | adapt | must |
| A2 | Welcome, how you want to read, name and photo | Page over the window | 480 column; Return is Continue | adapt | must |
| A3 | "Welcome back" when iCloud had a profile | Same step | | keep | must |
| A4 | `shelf://add-source` link asks, then adds a server or changes a login | Dialog over any tab, or after the reader closes | Clicking a link brings Shelf to the front | keep | must |
| A5 | Server added banner, "X asked to join" banner | Bottom of the window, clear of titles and buttons | Click to dismiss or open. Good news leaves after 4 seconds, but not while the pointer is on it; a problem stays until dismissed | adapt | must |
| A6 | Refresh when the app comes to the front | Same | Also every 15 minutes while Shelf runs, and with ⌘R | adapt | must |
| A7 | Background refresh when the app is closed | Runs while Shelf is open or hidden, not after Quit | A timer; remove the iOS background task | adapt | must |
| A8 | Reading place saved when the app leaves the screen | Saved after every page turn, and on close, hide and quit | ⌘Q ends the app at once, so do not wait for the background event | adapt | must |
| A9 | Theme or accent change waits while a book is open | Same | | keep | must |

### Library

| # | iPhone | On the Mac | What changes | | |
|---|---|---|---|---|---|
| L1 | Search titles and authors; Reading now shrinks | Field in the title row | ⌘F focuses it; Esc clears, then leaves it | adapt | must |
| L2 | Sort & filter: Recent, Title, Author, Progress, reverse, tags, clear | Menu at its button | | keep | must |
| L3 | Chosen tags as removable pills | Same | | keep | must |
| L4 | Floating search and filter buttons after scrolling | Same | Search focuses the field | keep | must |
| L5 | Reading now stack: swipe, dots, open, Continue | Same stack | Two-finger swipe, drag, dots, and ‹ › on hover; ← → when focused | adapt | must |
| L6 | Reading now grid, and the switch between the two | Same | | keep | must |
| L7 | Group marks and badges on covers | Same | Names in a tooltip | keep | must |
| L8 | Collection tabs with counts | Same row; scrolls sideways when full | | keep | must |
| L9 | Hold a collection: Rename, Delete | Right-click | | adapt | must |
| L10 | Cover grid, 2 to 4 columns | Grid fits as many covers as the width allows | The setting becomes cover size, see S5 | adapt | must |
| L11 | List | Same | One row per book, whole row clicks | keep | must |
| L12 | Titles, percent, progress bar, New, Done | Same | Full title in a tooltip when cut | keep | must |
| L13 | ··· under a cover: Mark finished or unread, Add to collection, Change cover, Use the original cover, Delete | ··· always visible, as on iPhone, and right-click | Both show the same menu | adapt | must |
| L14 | Change cover from Photos | Photo picker | Also "Choose a file…" when Photos is empty or unavailable [check] | adapt | must |
| L15 | Delete asks first | Dialog | Wording, section 7 | keep | must |
| L16 | Server guide card with × | Same | Width capped | keep | must |
| L17 | Empty Library, empty collection, no matches | Same | Library also offers Add Books | adapt | must |
| L18 | Add to collection, New collection | Card at 480 | Return adds | adapt | must |

### Book and series pages

| # | iPhone | On the Mac | What changes | | |
|---|---|---|---|---|---|
| B1 | Read or Continue, Add to library with progress and failure | Same | Return on a focused page reads | keep | must |
| B2 | Suggest to a group | Header button, dialog | | keep | must |
| B3 | ··· menu: Rate and review, Mark finished, Add a tag, covers, Remove | Menu at the button | | keep | must |
| B4 | Tags; hold one to remove it | × on hover, and right-click | | adapt | must |
| B5 | Description, More and Less | Same | Text can be selected | keep | must |
| B6 | Chapters, oldest or newest first, open at one | Same | Whole row clicks | keep | must |
| B7 | Not downloaded note, "Keep a copy" | Same | Wording | keep | must |
| B8 | Edition details | Same | Text can be selected | keep | must |
| B9 | "How was it?" and "At the end?" prompts | Same | | keep | must |
| B10 | Group-finished version: comments, group reviews | Same | | keep | must |
| B11 | Review editor: stars, words, count | Page, 480 column | Click or 1–5 for stars; ⌘Return saves | adapt | must |
| B12 | Series: Start or Continue, Add all, Add the missing ones, Adding n of N | Same | | keep | must |
| B13 | Series: Mark all read or unread, Remove, chapter states, tags | Same | | keep | must |
| B14 | No way to look for new chapters by hand | ••• menu and ⌘R; opening a series from the Library looks too | | adapt | must |

### Reader

| # | iPhone | On the Mac | What changes | | |
|---|---|---|---|---|---|
| R1 | Swipe to turn | Two-finger swipe, arrows, Space, edge click | Section 4 | adapt | must |
| R2 | Tap shows and hides the bars | Click, or move the pointer to the top or bottom edge | Section 4 | adapt | must |
| R3 | Progress card: chapter, percent, scrubber with bubble | Same card | Drag or click the track | adapt | must |
| R4 | Chapters panel | Card at the chapter name | Opens scrolled to the current one; ↑ ↓ Return | adapt | must |
| R5 | Reading options panel | Card at "…" | | adapt | must |
| R6 | Book format: left to right, right to left, continuous | Same | | keep | must |
| R7 | Comic format: right to left, left to right, top to bottom, continuous | Same | | keep | must |
| R8 | Page themes: Light, E-ink, Dim, Black; Match app theme | Same | | keep | must |
| R9 | Fonts, text size, margins | Same | ⌘+ and ⌘− change size | keep | must |
| R10 | Two pages side by side, comics turned sideways | Comics and books, from 1100 wide | On at first; one switch each | adapt | must |
| R11 | Running title, page number, pages left | Same | With two pages, one count, not two | keep | must |
| R12 | Pull past the end for the next or previous chapter | End-of-chapter card with a button | Section 4 | adapt | must |
| R13 | "Not downloaded", "Last chapter" at the end | Same card, no button, or Try again | | adapt | must |
| R14 | Chapters read straight from a server | Same | | keep | must |
| R15 | Select text, then Comment | Drag, then a small Comment button by the selection | Section 4 | adapt | must |
| R16 | Double tap a paragraph to comment on it | Triple-click selects the paragraph, then R15 | A double-click selects a word on a Mac | adapt | must |
| R17 | Tap a highlight to open its comments | Click | Pointer becomes a hand | keep | must |
| R18 | Double tap a picture for the viewer | Double-click | Pinch, ⌘+ and ⌘− zoom; Esc closes | adapt | must |
| R19 | Swipe up for the page's comments | ⌥⌘C, or Comments in "…" | A two-finger swipe up is a scroll on a Mac | adapt | must |
| R20 | Comic: hold or double tap to comment on the page | Right-click, or ⇧⌘M | Double-click zooms | adapt | must |
| R21 | Comic: comment badge in the page corner, red when unread | Same | | keep | must |
| R22 | Comic: pinch and double-tap zoom, drag to move | Pinch, double-click, ⌘+ ⌘− ⌘0, two-finger or drag to move | | adapt | must |
| R23 | First book: choose how pages look | Card in the middle | ← → chooses, Return accepts | adapt | must |
| R24 | "Couldn't open this book", Close | Same | Esc and Return close | keep | must |
| R25 | Progress shared with groups on close | Same | Also on quit and window close | keep | must |

### Comments

| # | iPhone | On the Mac | What changes | | |
|---|---|---|---|---|---|
| C1 | Comments panel from the bottom | Docked at the right, 380 wide, full height | Section 4 | adapt | must |
| C2 | Count, group filter | Same | | keep | must |
| C3 | Replies, "View more replies", Reply | Same | Replying to… shows above the field; Esc clears it | keep | must |
| C4 | Like | Same | No haptic | keep | must |
| C5 | Hold a comment: Edit, Delete, Report, Block | ··· on hover, and right-click | | adapt | must |
| C6 | Composer, "Posting to" | Same | Return is a new line; ⌘Return sends | adapt | must |
| C7 | GIFs | Card above the composer | Hidden when the server has no GIF search, as on iPhone | keep | must |
| C8 | Up to four photos and videos, with size errors | Photo picker | Plus "Choose files…" [check]. Drop and paste: later | adapt | must |
| C9 | Photo and video viewer | Over the window | ← → between them, Esc closes | adapt | must |
| C10 | Comments ahead: waiting, read early, hide | Same | | keep | must |
| C11 | Delete and report dialogs | Dialogs | | keep | must |
| C12 | Comment tour: 2 of 10, arrows, passage | Glass bar in the page area | ⌥⌘↑ and ⌥⌘↓ | adapt | must |
| C13 | Visit from Activity: "Back to Activity", "Return to Ch. 4 · 38%"; records nothing until you return | Same | ⌘[ is Back to Activity | keep | must |
| C14 | "Continue at Ch. 11 · 80%", when a slow server says where another device left off once the book is open; ✕ stays | Same | Clear of the first line of text | keep | must |

### Groups

| # | iPhone | On the Mac | What changes | | |
|---|---|---|---|---|---|
| G1 | No groups yet: Join with a code, Start a group | Same | | keep | must |
| G2 | Group tiles, two across | As many as fit | | adapt | must |
| G3 | Hold a tile: Notifications, Settings, Leave or Disband | ··· on hover, and right-click | | adapt | must |
| G4 | "Join again to use this group" | Same | Wording | keep | must |
| G5 | Activity, Join and Start buttons | Same | | keep | must |
| G6 | Join: code, name, posting rules | Page, 480 column | Code field takes a paste; Return continues | adapt | must |
| G7 | Start a group, then the invite code with Copy and Share | Same | Copy leads; Share opens the Mac share menu | adapt | must |
| G8 | Group page checks every 15 seconds, pull to refresh | Same polling while the window is in front | ⌘R in place of the pull | adapt | must |
| G9 | "How group books work" | Card | | keep | must |
| G10 | Featured book: swipe or use the rail | Rail, two-finger swipe, ‹ › on hover | | adapt | must |
| G11 | Join, Get it, Start, Continue, Rate it, Reviews | Same button | | keep | must |
| G12 | ··· and hold menus on a book | ··· and right-click, same menu | | adapt | must |
| G13 | Progress line opens each person's bar | Same | Click to open | keep | must |
| G14 | Suggest: search, All, Unread, Reading | Card, 480 | Search has focus | adapt | must |
| G15 | Finished together, See all | Same | Right-click for its menu | keep | must |
| G16 | Missing copy and different copy dialogs | Same | File chooser opens for "Choose the file" | keep | must |
| G17 | Group gone notice | Same | Wording | keep | must |
| G18 | Members: invite code, roster, only theirs, block, report, remove | Same | | keep | must |
| G19 | Reports, Dismiss | Same | | keep | must |
| G20 | Group settings: name, photo, rules for books, your name and photo, read along, new code, leave, disband | Same | | keep | must |
| G21 | Group reviews, Move to Finished together | Same | | keep | must |
| G22 | Activity: groups, All, Replies, Unread, New, Earlier, Mark all read | Same | ⌘R in place of the pull | adapt | must |

### Discover and servers

| # | iPhone | On the Mac | What changes | | |
|---|---|---|---|---|---|
| D1 | Upload a file, in the header | "Add books", in Library and Discover | ⌘O, and drop files anywhere on either tab | adapt | must |
| D2 | No server: Connect a server, Add from Files, guide | Same card | Wording | keep | must |
| D3 | Search on submit, caption, clear | Same | ⌘F, Return searches | adapt | must |
| D4 | Results: yours, on a server, can be fetched; Add, Retry, stages | Same | Fetching is left out of the App Store build, as on iPhone | keep | must |
| D5 | Browse grid, source chips, Sort & filter, more on scroll | Same | As many covers as fit | adapt | must |
| D6 | Pull to refresh | ⌘R | The error card has a Try again button | adapt | must |
| D7 | Cards: sign in again, waiting for access, asked to join, set up extensions | Same | | keep | must |
| D8 | Servers list with status, Edit, Folders, Extensions | Same | | keep | must |
| D9 | Hold a request: Forget this request | ··· on hover, and right-click | | adapt | must |
| D10 | Folders: browse, search, Show more | Same | ⌘F | keep | must |
| D11 | Add a server: Connect, or Ask for a login | Card, 480 | Return connects | adapt | must |
| D12 | Edit server: name, address, sign in again, delete my login, remove | Same | | keep | must |
| D13 | Sign in another device, with a QR code and a link | Same | Copy link and Share. A Mac cannot scan, so signing a Mac in uses the link or the typed login | adapt | must |
| D14 | People: waiting, can read, add, reset, remove | Same | | keep | must |
| D15 | Requests to join: waiting, cancel, You're in | Same | | keep | must |
| D16 | Extensions: search, install, update, remove, filters | Same | Not in the App Store build, as on iPhone | keep | must |

### Settings

| # | iPhone | On the Mac | What changes | | |
|---|---|---|---|---|---|
| S1 | Settings list and pages | The tab, one 680 column, pages pushed | ⌘, opens it. No separate window | adapt | must |
| S2 | Theme: Auto, Light, Dark, Dim, E-reader | Same | Auto follows the Mac | keep | must |
| S3 | Accent, custom color | Same dots; custom opens a card, "Add a color" | The card has 12 hues in 5 shades. "Any other color" in it opens the system color panel | adapt | must |
| S4 | App icon: colors, dark, Chill guy | Same row and page | Shown in the Dock, by Shelf while it runs and by its Dock plug-in once it has quit. Finder keeps the standard icon, since a sandboxed app may not change its own file | adapt | must |
| S5 | Library rows: Reading now, Layout, Columns, Sort, Titles, Progress | Same rows | Columns becomes "Cover size": Large, Medium, Small, stored in the same key as 2, 3, 4 | adapt | must |
| S6 | Profile photo: pick, move, scale | Card | Drag to move; pinch, scroll or slider to scale | adapt | must |
| S7 | Name | Same | | keep | must |
| S8 | iCloud backup: on, back up now, delete the copy | Same | Off in builds with no Apple account; say so with the existing row | keep | must |
| S9 | Save a backup file, restore from server or file | Save and Open panels | | adapt | must |
| S10 | Groups: on or off, your groups, comments, badges, read along, name | Same | | keep | must |
| S11 | Notifications: allow, replies, comments, members, suggestions, per group | Same | Wording; "Turned off" opens System Settings [check], else says where to look | adapt | must |
| S12 | Reader: preview, theme, size, fonts, margins, spacing, comments, separate theme | Same | | keep | must |
| S13 | Add a font; hold it to remove | Open panel | × on hover, and right-click | adapt | must |
| S14 | Collections: open on, new, rename, delete | Same | | keep | must |
| S15 | Drag to reorder collections | Drag the handle | Move up and Move down in the right-click menu | adapt | must |
| S16 | Help: guides, topic, message, email, send | Same | Always opens the mail app with a mailto link. The iOS composer reports it cannot send | adapt | must |
| S17 | About: credits, support link, privacy, version | Same | Support link not in the App Store build, as on iPhone | keep | must |

### Profile

| # | iPhone | On the Mac | What changes | | |
|---|---|---|---|---|---|
| P1 | Profile card, Share | Same | Mac share menu | keep | must |
| P2 | Books read, Pages read, Backlog counts | Same | | keep | must |
| P3 | Completed grid, stars, Rate | Same | As many covers as fit | keep | must |
| P4 | Backlog: search, add, remove | Same | ⌘F | keep | must |
| P5 | Hold a book in either list | ··· on hover, and right-click | | adapt | must |

### System

| # | iPhone | On the Mac | What changes | | |
|---|---|---|---|---|---|
| Y1 | Notifications posted by the app when it checks | Notification Center | Only while Shelf runs. Click opens the item | adapt | must |
| Y2 | No banner while reading | Same | | keep | must |
| Y3 | Haptics: chapter pull, holds, likes | None | A Mac has nothing to play them on outside the trackpad, and nothing depends on them | drop | – |
| Y4 | Push registration (switched off on iPhone too) | None | Not in use on iPhone; remove the dormant code and its wording | drop | – |

## 3. Input

### Gestures

| iPhone | Mac |
|---|---|
| Tap | Click |
| Hold for a menu | Right-click, and a ··· button, always visible or on hover and focus. Never right-click alone |
| Swipe sideways between things | Two-finger swipe, drag, ‹ › on hover, arrow keys |
| Swipe from the edge to go back | Back button, ⌘[. Two-finger swipe back on pushed pages [check]: later |
| Swipe up for comments | ⌥⌘C, or Comments in "…" |
| Pull to refresh | ⌘R. `.refreshable` can stay: its control loads without a crash in a small Mac-idiom test app. Whether a trackpad pull triggers it is untried [check]; ⌘R does not depend on it |
| Pull past the last page | End-of-chapter card |
| Pinch | Trackpad pinch, ⌘+ ⌘− ⌘0 |
| Drag down to close a sheet | Esc, ×, click outside |

### Pointer

| Where | On hover | |
|---|---|---|
| Buttons, rows, tabs, chips | A visible hover state and, where it acts as a link, the hand | must |
| Covers | Small lift. The Library's ··· under a cover is always visible; elsewhere it appears on hover | must |
| Icon-only buttons | Tooltip with the name, and the shortcut if there is one | must |
| Disabled buttons | Nothing | must |

Right-click works on: covers, collection tabs, tags, group tiles, group books,
comments, comic pages, Completed and Backlog books, fonts, collections in
Settings, join requests. Each shows exactly the menu its ··· shows.

### Files

| Action | Result | |
|---|---|---|
| Drop EPUB, CBZ or ZIP on Library or Discover | The page dims with "Drop to add to your library". Files are copied, never moved | must |
| Several files | All are added. One bad file does not stop the rest; one message names what failed | must |
| Other kinds of file | No drop state, no copy | must |
| Drop while a card, dialog or book is open | Refused | must |
| One book added | Library shows it, focused | must |
| Double-click an EPUB or CBZ in Finder, or drop it on the Dock icon | Adds it and opens its page, or the page of the same file already in the library. While a book is open, its page waits until you close it. Shelf offers to open these files but does not claim to be the default | must |
| Drag a book out | | later |

The same import code serves ⌘O, the button and the drop.

### Shortcuts

| Keys | Does | Where |
|---|---|---|
| ⌘1 ⌘2 ⌘3 ⌘4 ⌘5 | Library, Discover, Groups, Settings, Profile. Numbers do not shift when Groups is off; ⌘3 is then disabled | Outside the reader |
| ⌘, | Settings | Outside the reader |
| ⌘O | Add Books… | Outside the reader |
| ⌘F | Search on this page | Library, Discover, folders, Backlog, Suggest, Extensions |
| ⌘R | Refresh. In the Library and on a series, checks its server for new chapters | Library, series, Discover, group, Activity, members, reviews |
| ⌘[ | Back; closes a book | Everywhere |
| ⌘W | Closes the book if one is open, or else the window [check]. If the system keeps ⌘W for the window, ⌘[ still closes the book | Everywhere |
| Esc | Closes the topmost thing | Everywhere |
| Return | The main button of a card or dialog | Cards |
| ⌘Return | Sends a comment, saves a review | Composer, editor |
| → ← | The page on that side. In a right-to-left book ← goes forward | Reader |
| Space, ⇧Space | Forward, back | Reader |
| Page Down, Page Up | Forward, back | Reader |
| ↓ ↑ | Scroll a little | Continuous and top-to-bottom reading |
| ⌥⌘→ ⌥⌘← | Next and previous chapter, not side | Reader |
| ⌥⌘T | Chapters | Reader |
| ⌥⌘O | Reading options | Reader |
| ⌥⌘C | Comments on this page | Reader |
| ⇧⌘M | Comment on the selection, or on the page with nothing selected | Reader |
| ⌥⌘↓ ⌥⌘↑ | Next and previous comment | Comment tour |
| ⌘+ ⌘− ⌘0 | Text size in a book; zoom in a comic or picture | Reader |
| ⌃⌘F | Full screen | System |

A focused text field always wins: arrows, Space and Return type there and never
turn a page. Pressing and holding an arrow turns pages one after another and
never skips one. At the end of a chapter the forward keys stop at its card; a
second press goes on.

### Menu bar

Commands that do not apply are disabled, not hidden. All of these are must.

| Menu | Shelf's items |
|---|---|
| Shelf | About Shelf (opens Settings › About), Settings… |
| File | Add Books…, Close Book or Close Window. No New, Open Recent, Save or Print |
| Edit | System items; Find |
| View | The five tabs, Refresh, Bigger Text, Smaller Text, Actual Size, Full Screen |
| Book | Next Page, Previous Page, Next Chapter, Previous Chapter, Chapters, Reading Options, Comments, Comment on Selection, Mark as Finished |
| Window | System items |
| Help | Shelf Help (Settings › Help & Feedback) |

Remove the Format menu that Catalyst adds. Use SwiftUI `.commands`; the front
screen says which commands apply.

### Focus order

| Screen | Order |
|---|---|
| Tab screens | Tabs, header buttons, search, filter, content in reading order |
| Pushed pages | Back, header buttons, main button, content |
| Cards and dialogs | First field or main button. Focus stays inside, and returns to what opened it |
| Reader | Page, then Back, progress card, "…", comments panel |

A cover grid is one stop: arrows move inside it, Return opens, and the menu key
or VoiceOver action opens ···. [check] If grid focus is not workable, each cover
is its own stop. Every focused control shows the accent ring, for keyboard use
only.

## 4. The reader

### Turning pages

| Subject | Decision | |
|---|---|---|
| Two-finger swipe | Follows the fingers and turns one page per swipe, momentum included [check]. If the pager skips or sticks, take the swipe ourselves and turn one page | must |
| Mouse wheel in paged reading | Does nothing | must |
| Edges | The outer 72 points each side show a glass ‹ or › on hover; a click there turns the page. No chevron where there is nowhere to go | must |
| Click elsewhere | Shows or hides the bars, after the double-click wait. A drag, a link, a highlight, a picture or clearing a selection does not count | must |
| Click-and-drag on a page of text | Selects text. It never turns the page | must |
| Animation | Same slide as a swipe. None with Reduce Motion | must |

### One page or two

| Case | Pages |
|---|---|
| Book, page area 1100 or wider, switch on | Two |
| Book, narrower, or switch off | One, never wider than the measure in `ui.md`, centered |
| Comic, 1100 or wider, switch on, sideways reading | Two, paired and ordered as on a sideways iPhone. A page wider than it is tall takes the whole area [check]; if Readium pairs it anyway, that is acceptable |
| Continuous or top to bottom | One column. The switch is dimmed |

Set the count from the page area (`columnCount` for books, `spread` for comics).
Readium's automatic setting decides by its own rules, not by our width. When the count or width changes,
the first word on screen before is on screen after.

### Bars

| Event | Bars |
|---|---|
| A book opens | Shown, then hidden after 2.5 seconds |
| Pointer within 72 points of the top or bottom | Shown |
| Pointer still for 2.5 seconds, or a page turn | Hidden |
| Pointer on a bar, a card open, keyboard focus on a bar, VoiceOver on | Stay |
| Click on the page | Toggles |
| Shown by a click | Stay until a click or a page turn |

Bars float over the page and never move the text: a changed inset repaginates
the book. The pointer hides with the bars [check] and returns when moved.

### End of a chapter

| Next chapter | The card says |
|---|---|
| Ready | "Next: Chapter 43", a button. Click, Return, or a forward key again |
| Still loading | "Opening Chapter 43…" |
| Not in the library and no connection | "Chapter 43 isn’t downloaded." Try again |
| None | "Last chapter", and the rating prompt if there is one |

The first page of a chapter has the same for the previous one, on a back key or
swipe. Filling the circle by swiping past the end is later.

### Selecting and commenting

| Step | Behavior |
|---|---|
| Select | Drag, double-click for a word, triple-click for a paragraph, Shift-click to extend |
| On release | A small glass "Comment" button beside the selection, inside the window. Shown only when the iPhone would offer Comment |
| Right-click | System menu with Copy, Look Up and Translate, plus Comment [check]. The button above is the fallback, so Comment is never lost |
| Click Comment | The panel opens with the passage quoted and the field focused. The selection stays marked |
| Comic | The comment is about the page. With two pages, the one that was right-clicked; ⇧⌘M uses the first in reading order |

### Comments panel

| Subject | Decision |
|---|---|
| Place | Docked right, 380 wide, full height, at every window size. No scrim; the page stays usable |
| One page | The page area narrows. Where the text column still fits it moves left and does not reflow |
| Two pages | One while the panel is open, two again after. The passage commented on stays visible |
| Comic | The page scales to the room left |
| Progress card and "…" | Belong to the page area and move with it |
| Turning a page | The panel follows to the new page, unless something is typed or attached. Then it stays, and says which page it is about |
| After sending | It follows the current page again |
| Esc | Clears "Replying to", then closes. With something typed it asks "Discard this comment?" |
| Other cards | Chapters and Reading options open over the page without closing the panel |
| Closing the book with something typed | Asks the same question |

## 5. States

| State | What the person sees | |
|---|---|---|
| No books | Empty hint, Add Books, Discover. Dropping works on it | must |
| Nothing found | "No matches", with Clear | must |
| Loading | The iPhone's placeholders. No spinner for less than 0.3 seconds. Old content stays while new loads | must |
| Offline | Library and downloaded books work. Discover and Groups keep what they had, with one line saying it is offline and Try again | must |
| Server off | Its status reads Offline; other servers still answer | must |
| Error | What failed and what to do, with a button. Never only a log | must |
| Signed out | Discover: "Sign in again" card. Group: "Join again" on its tile. Downloaded books still open | must |
| Sign-in could not be saved | It works until Shelf quits. Banner "Couldn’t save your sign-in", which says you will have to sign in or join again. A build signed without a team is always refused by the Keychain, so this must not block adding a server or joining | must |
| Library file will not open | Dialog "Shelf couldn’t open your library", with OK and Show in Finder. The old file is kept and a new library starts | must |
| Library could not be saved | Banner "Couldn’t save your library", which says to make room before quitting | must |
| Server's books are at another address | Discover card "<Server> uses another address", with the full address in the text and on its button. Nothing is sent there before the click. The server moves only once it answers there; if it does not, the card says why. When the move is from https to http, the card also says the password would be sent unencrypted | must |
| Waiting for access | The request card; "You can add books from your Mac while you wait." | must |
| Book will not open | Error page with Close; the library is unchanged | must |
| Disk full while adding | Name the book, say there is no room, leave no partial file | must |
| 5,000 books | The grid draws only what is near the window. Scrolling and typing in search do not stall. Try it with generated entries | must |
| 500 chapters | Same, and Chapters opens at the current one | must |
| Long title | Two lines under a cover, then "…" and a tooltip. In full on the book page | must |
| Long collection or group name | One line, "…", tooltip | must |
| 940 × 600 | Every screen usable, no sideways scrolling, buttons of a card always reachable: its content scrolls and its buttons do not | must |
| Full screen on a wide display | Content keeps its width and centers. The reader stays at two pages | must |
| Wake from sleep | Refresh once; no burst of errors while the network returns | must |

## 6. Accessibility

| Subject | Decision | |
|---|---|---|
| Keyboard only | Everything in section 2 can be done without a pointer, with the system's Keyboard Navigation on | must |
| Hover | Nothing is found by hover alone. What hover shows, focus shows too | must |
| VoiceOver: covers | One element: title, author, progress, group. Its ··· items are actions | must |
| VoiceOver: reader | The page reads as text. Next page and Previous page are actions. Bars stay shown | must |
| VoiceOver: panels | Opening one moves to its title; closing returns to what opened it. Page and panel are both reachable | must |
| VoiceOver: changes | Announce "Added to your library", "Comment sent" and errors | must |
| Labels | Every icon-only button has one, and it matches the tooltip | must |
| Reduce Motion | No slides, lifts or stack animation; a short fade. The cards change at once | must |
| Reduce Transparency | Glass becomes a solid surface from the tokens, with its border. System glass does this itself; check our own | must |
| Increase Contrast | Hairlines and muted text use the stronger token | must |
| Color | Unread, progress and errors are never shown by color alone | must |
| Text size | macOS has no Dynamic Type for Catalyst. Reader size is its own setting; app text at a larger size is later | later |

## 7. Wording

"Mac" replaces "phone" only where it means this device. Text about someone
else's phone stays. "Click" replaces "tap"; "right-click" is not needed in copy
because every menu has a ··· button.

| File | iPhone | Mac |
|---|---|---|
| `ShelfApp` | …now uses your own login on this phone. | …now uses your own login on this Mac. |
| `ShelfApp` | A link wants this phone to use… | A link wants this Mac to use… |
| `NotificationSettings` | Turned off for Shelf in iOS Settings | Turned off for Shelf in System Settings |
| `NotificationSettings` | On · Push to this phone | On |
| `NotificationSettings` | You’ll get these when Shelf checks your groups. That can take a while if you haven’t opened the app. | You’ll get these while Shelf is open. It checks your groups every 15 minutes. |
| `NotificationSettings` | You’ll get these right away… (both forms) | Remove, with push |
| `SettingsView` | You left it, or it was removed from this phone. | You left it, or it was removed from this Mac. |
| `HelpView` | iOS 26.0, in the message | macOS and its version. `UIDevice` says "iPadOS" here; use `ProcessInfo` |
| `AppIconChoice` | Pick how Shelf looks on your Home Screen. | Pick how Shelf looks in the Dock while it’s open. |
| `CommentTour` | This page isn’t on your phone. | This page isn’t on your Mac. |
| `AppearanceSettings` | Columns: 2 columns, 3 columns, 4 columns | Cover size: Large, Medium, Small |
| `Tokens` | Light or Dark, following your phone | Light or Dark, following your Mac |
| `ProfileSettings` | Your profile stays on this phone. | Your profile stays on this Mac. |
| `ProfileSettings` | Sign in to iCloud in iOS Settings to keep a copy. | Sign in to iCloud in System Settings to keep a copy. |
| `ProfileSettings` | will replace what’s on this phone… | will replace what’s on this Mac… |
| `CloudProfile` | Your iCloud account needs attention in iOS Settings. | Your iCloud account needs attention in System Settings. |
| `DiscoverView` | Upload a file | Add books |
| `DiscoverView` | Add from Files / Choose books saved on your phone. | Add from your Mac / Choose EPUB or CBZ files, or drop them here. |
| `DiscoverView` | Downloading to this phone… | Downloading to this Mac… (and a Mac symbol) |
| `DiscoverBrowse` | …and that the server is on, then pull down to try again. | …and that the server is on, then try again. |
| `Follows` | …or tap Get it in its group. | …or click Get it in its group. |
| `LibraryView`, `BookPage` | …is deleted from this phone. | …is deleted from this Mac. |
| `LibraryView` | Go to Discover to connect a server or add books from your phone. | Add books from your Mac, or connect a server in Discover. |
| `LibraryView` | Find a book in Discover, or add your own from your phone. | Find a book in Discover, or add your own from your Mac. |
| `LibraryView` | To add a book, tap ··· under its cover. | To add a book, click ··· under its cover. |
| `BookPage`, `SeriesPage` | Files (where a book came from) | This Mac |
| `BookPage` | This isn’t saved on your phone, so it won’t open offline. | This isn’t saved on your Mac, so it won’t open offline. |
| `ReadingNowStyles` | Swipe through your covers | Flip through your covers |
| `ChapterPull` | Pull for… / Release for… | Next: … / Previous: … |
| `GroupReviews` | Tap a star | Choose a star |
| `GroupScreens` | …Add one from Discover or from Files. | …Add one from Discover or from your Mac. |
| `ClubsView` | Join again to use this group on this phone | Join again to use this group on this Mac |
| `GroupFlows` | …didn’t accept this phone’s login. | …didn’t accept this Mac’s login. |
| `GroupView` | …then tap Get it again. (twice) | …then click Get it again. |
| `GroupView` | Remove from this phone | Remove from this Mac |
| `JoinRequests` | It was cancelled on this phone. | It was canceled on this Mac. |
| `JoinRequests` | You can add books from your phone while you wait. | You can add books from your Mac while you wait. |
| `ExtensionsView` | …installed on your server, not on this phone. | …installed on your server, not on this Mac. |
| `SourcesView` | …deleted from this phone. / …removes the server from this phone. | …deleted from this Mac. / …removes the server from this Mac. |
| `AccountsView` | …stay on their own phone. | …stay on their own device. |
| `AccountsView` | You’ll get a code for them to scan with their phone’s Camera… | You’ll get a code for their phone’s Camera, and a link for a Mac… |
| `AccountsView` | Every phone signed in as… until it scans the new code. | Every device signed in as… until it uses the new code or link. |
| `AccountsView` | Scan this with your other device's Camera. / …'s phone Camera. | Same, then: "On a Mac, open the link instead." |
| `AccountsView` | Send the link instead | Share link, beside Copy link |
| `AccountsView` | Anyone who scans this is signed in as you. | Anyone with this code or link is signed in as you. |

The sign-in link holds a password. Copy link keeps it out of Universal
Clipboard and clears it after two minutes if it is still there [check]; the
fallback is the Share menu only. The link never goes in a log.

New text: "Drop to add to your library", "Discard this comment?" (Discard, Keep
writing), "Chapter 43 isn’t downloaded.", "On a Mac, open the link instead."
