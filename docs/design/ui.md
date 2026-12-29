# Shelf for Mac: how it looks

The iPhone app is the reference. **Every size, color, weight and shape not
listed here is the iPhone's, unchanged.** A change is listed only when the Mac gives
a reason for it: a pointer, a keyboard, or a wide window that resizes. `ux.md`
decides behavior; this file decides appearance.

- Sizes are points at the Mac's own scale: 1 pt here is 1 pt on screen.
- Every color, font and space comes from `Token` and `TextStyle`. No literals.
- Themes: Auto, Light, Dark, Dim, E-reader. There is no Paper; Dim replaced it.

## 1. Widths

Lay out from the width of the view, not the window. Three checks, used everywhere:

| | Narrow | Default | Wide |
|---|---|---|---|
| Window | 800 | 1200 | 1700 |
| Page padding, each side | 32 | 32 | 32, then centered |
| Library, Discover, Groups, Profile: content | 736 | 1136 | 1280 (max) |
| Book, series, group: content | 736 | 968 (max) | 968 |
| Settings, servers, lists: content | 680 (max) | 680 | 680 |
| Welcome, Join, Start, review editor, Activity: content | 480 (max) | 480 | 480 |

Everything on a screen shares one column: title, header buttons, sections and
grid all start and end at its edges. Text never runs wider than 640.

| Vertical | |
|---|---|
| Title bar | 32, drawn by the system. Full screen has none; the same room stays clear, and the sidebar's button moves over the rows' icons |
| Header row | Starts 16 under the title bar, 44 high |
| Header to first section | 32 |
| Between sections | 32; 44 between Reading now and the collections row |
| End of a page | 64 clear; 104 on a group, for the round Suggest button |

### Cover grids

`GridItem(.adaptive(minimum:))`, 20 between columns, 28 between rows, covers 2:3.

| Cover size | Stored as | Minimum | 800 | 1200 | 1700 |
|---|---|---|---|---|---|
| Large | 2 | 200 | 3 | 5 | 5 |
| Medium (first choice) | 3 | 150 | 4 | 6 | 7 |
| Small | 4 | 120 | 5 | 8 | 9 |

Library follows the setting. Discover, folders, Completed, Backlog and Finished
together are always Medium. A short last row stays left aligned.

## 2. Tokens

| Token | Now | Mac | Why |
|---|---|---|---|
| `Token.pageGutter` | – | **new**, 32 | Page sides. `gutter` (20) stays for sheets, cards and panels |
| `Token.Width.page` | – | **new**, 1280 | |
| `Token.Width.detail` | – | **new**, 968 | 240 + 48 + 680 |
| `Token.Width.column` | – | **new**, 680 | |
| `Token.Width.flow` | – | **new**, 480 | Flows and sheet cards |
| `Token.Width.dialog` | – | **new**, 360 | |
| `Token.Width.panel` | – | **new**, 380 | Comments |
| `Token.Width.text` | – | **new**, 640 | Blurbs, and one reader page |
| `Token.hover` | – | **new**, ink at 4%; Dark and Dim 7%; E-reader 6% | Behind a row or plain button under the pointer |
| `Token.accentWashHover` | – | **new**, accent at 16%; Dark and Dim 42% | A washed button under the pointer |
| `Token.buttonHeight` | 48 | 44 | What Continue and Add to already are |
| `Token.tabBarClearance` | 120 | rename `pageBottom`, 64 | No tab bar at the foot |
| `glassFill`, `glassRim`, `glassHighlight`, `glassIsFrosted` | unused | remove | System glass |
| `tabWash` (and in `Palette`) | unused | remove | |
| `glassFill`, `glassRim`, `glassHighlight` on `ReaderPalette` | reader | remove with `readerGlass` | System glass |

`hover` and the hover wash belong in `Theme.Palette` beside `fill` and `wash`.

## 3. Type

No role changes size. Three uses change role:

| Where | iPhone | Mac |
|---|---|---|
| Book and series title, two columns | 24 / 540 | `display`, 32 / 540 |
| Book and series title, one column | 24 / 540 | 26 / 540, as Reading now's title |
| Group's featured title | 22 / 540 | 26 / 540 |

`TextStyle.tab` goes away: the system draws the tab labels. Dynamic Type does not
apply on the Mac, so the sizes are fixed.

## 4. Controls

### Sizes

| Control | Drawn | Pointer target |
|---|---|---|
| Pill button | 44 high; as wide as its words, 20 padding | Itself |
| Pill in a 480 card, a 360 dialog or the book page's 240 column | Full width | Itself |
| Header pill (Add books, Servers, Join, Start) | 36 | 44 high |
| Round button | 40; 44 beside a search field | 44 |
| Search field | 44 high, 320 wide, shrinks to 180 | Itself |
| Chip | 32 | 32 |
| Icon at the end of a row, ··· under a cover, × on a tag | 16–20 | 28 or more |
| Settings row | 56; 64 with a second line | Whole row |
| Chapter row | 48 | Whole row |
| Menu or dropdown row | 36 (was 40, 44 and 48) | Whole row |
| Dropdown row with a second line | 52 (was 58) | Whole row |

### States

| | Hover | Pressed | Keyboard focus | Selected |
|---|---|---|---|---|
| Primary pill, Suggest button | Fill mixed 10% toward white | 72% opacity | Ring | – |
| Washed pill, round button | `accentWashHover` | 72% opacity | Ring | – |
| Row, chapter, comment | `hover`, radius 8, reaching 12 past the text each side; hairline stays | 72% opacity | Ring on the same shape | Accent words, 480 |
| Menu row | `hover`, radius 6 | – | Same as hover | Check mark |
| Chip (hairline, no fill, as iPhone) | `hover` inside the line | 72% opacity | Ring | Ink fill, canvas words |
| Underlined word (`TextLink`) | Goes to ink, underline stays | 72% opacity | Ring, radius 4 | – |
| Collection tab | Words go to ink | – | Ring | Ink, 540, 1.5 underline |
| Cover, group tile | Up 2, shadow black 18%, radius 10, y 10; 0.16 s | 72% opacity | Ring, radius 8 | – |
| Search field | Border goes to `textMuted` | – | 1.5 accent border, no ring | – |
| Swatch | – | 72% opacity | Ring outside the selection ring | `selectionRing` |
| Glass | System `.interactive()` | System | Ring | – |

- **Ring**: 2 wide, `Token.accent`, 2 outside the shape. Keyboard focus only.
- One `ButtonStyle` per kind, so no screen draws its own hover.
- Hover never moves layout and never adds a border.
- E-reader has no lift and no shadow: a hovered cover gets a 1 pt ink outline.
- Reduce Motion: no lift; the fills change at once.
- Tooltips are the system's (`.help`).

## 5. Glass

Glass is only for controls that float over content. Use the system's:
`.glassEffect(.regular.interactive(), in:)`. Neighbors 8 apart share a
`GlassEffectContainer(spacing: 8)`. No drawn rim, highlight or shadow on top.

| Glass | Shape | Glyph |
|---|---|---|
| Library, Discover: search and filter after the title row scrolls away | Two 44 circles, 8 apart, 12 under the title bar, right edge on the column | Ink |
| Stack and group's featured book: previous, next (hover or focus) | 36 circles, 8 inside the front cover's edges, centered on its height | Ink, 16 |
| Reader: Back, ··· | 44 circle | Page ink |
| Reader: progress card | Radius 24, 64 high | Page ink |
| Reader: page's comment count | Capsule, 26 high; solid red when unread, as now | Page ink |
| Reader: page-turn chevrons (hover) | 44 circle | Page ink |
| Reader: Comment beside a selection | Capsule, 36 high, 14 / 480, comment icon | Page ink |
| Reader: comment tour bar | Capsule, 44 high | Page ink |
| Reader: "Choose how pages look", first book only | Card, 480 wide, radius 26, centered 20 from the bottom | Page ink |

**Never glass**: covers, grids, rows, the header's washed buttons, sheets,
dialogs, menus, dropdowns, Chapters, Reading options, the comments panel, the
Suggest button. They are opaque: `Token.card`, or the page's surface in the reader.

| Case | What happens |
|---|---|
| Content under the title bar | Our own fade from the canvas. The system's edge effect is hidden: it draws a gray strip with a line under it |
| Reader | Give glass the page's own light or dark `colorScheme`, not the app's |
| E-reader | Our glass becomes `Token.background` with a 1 pt `rule` outline, no blur, no shadow. The title bar is solid, not a fade |
| Reduce Transparency | The system makes glass solid. Check each one in every theme; nothing of ours to draw |
| Increase Contrast | Our outline goes to `textMuted` |

One modifier does all of this: `shelfGlass(in:)`, replacing `readerGlass`.

## 6. Window and header

| Part | |
|---|---|
| Sidebar | 204 wide, 8 at the sides. Rows 34 high, 2 apart, 14 pt, icon then word; the open one in `fill`. Profile 44 high at the foot, with a 28 circle. `Token.card`, with a hairline `border` on its right; a shadow when it floats over the page, but not in E-reader |
| Update notice | In the sidebar, 6 above Profile: `fill`, radius 8, 12 inside. Title 13, version 12 in `textMuted`, then a primary pill 32 high, full width. With the sidebar hidden, a 6 dot in the accent on its button |
| Window title | Hidden |
| Tab root header | Title (`display`) left; buttons right |
| Pushed page header | Round Back left, buttons right, 12 apart; `ScreenTitle` on the next line where the iPhone has one |
| Banner | Card, 480 max, centered at the bottom of the window, up to three at once, the newest lowest |

## 7. Screens

### Library

| | 800 | 1200 | 1700 |
|---|---|---|---|
| Title row | Title; field 320, filter, Add books | Same | Same |
| Reading now, stack | Stack left, words right, bottoms aligned, 40 apart | Same | Same |
| Words | 335 | 440 (max) | 440 |
| Reading now, grid: columns | 4 | 6 | 7 |

- **Search** moves up into the title row. **Add books** is a round button with
  Discover's `tray.and.arrow.up`.
- **Stack**: front cover 200 × 300, up to **four** behind (iPhone: two), same 56
  step, 0.91 scale, darkening (10%, then 20%) and shadows. Give the stack its real
  width, 361 with four behind, or the gap to the words looks too wide.
- **Words**: title, byline, progress, then Continue, group mark and dots.
- **Collections row**, **tile** and its always visible ···: as iPhone.
- **List**: one row per book, `hover` on the row, content width 1280 max.
- **Empty**: 480 column, centered; Add books primary, Discover washed.

### Discover

- Title row: **Add books** and **Servers** pills at right.
- Second row: server chips left; field 320 and filter right. When the chips do not
  fit beside a 180 field, they take a row of their own above it.
- Then the count and sort line, and a Medium grid. Books you have stay at 45%.
- Cards (connect a server, sign in, waiting, error): 680 max, left aligned.

### Book and series

| | Under 1000 | 1000 and up |
|---|---|---|
| Layout | iPhone's: cover beside the title, the rest below | Two columns, 48 apart, scrolling together |
| Cover | 160 × 240 | 240 × 360 |
| Continue, Add to, library note | One row under the cover | Stacked under the cover, 240 wide, 12 apart |
| Eyebrow, title, author, rating, progress | Right of the cover, bottoms aligned | Top of the right column |
| Tags, blurb, chapters | Full width | Right column, 680 max |

The series page is the same with its own buttons. Edition details, reviews and
prompts follow the chapters in the same column.

### Groups

| | 800 | 1200 | 1700 |
|---|---|---|---|
| Tiles: columns (min 220, 20 apart) | 3 | 4 | 5 |
| Group page | 736 | 968 | 968 |

- **Tiles**: square, radius 14, as iPhone; ··· at top right on hover, white on black 28%.
- **Group page**: featured cover 200 × 300, words beside it, bottoms aligned, 32 apart.
  Continue and the comment count sit side by side at their own width.
- **Progress line, rail, Finished together**: iPhone sizes, full content width.
- **Suggest**: the 56 accent circle, 32 from the window's right and bottom edges.
- **Suggest a book**: 480 card, 560 high at most. **How group books work**: 480 card.
- **Members, group settings, reviews**: 680 column.
- **Join, Start**: 480 column, buttons full width.

### Activity

A 480 column, 48 under the header. Groups strip, then All / Replies / Unread, then
rows as iPhone. An unread row keeps its pink dot at every hover state.

### Profile

As iPhone: photo, name and counts centered in the page. Completed and Backlog are
Medium grids. Search in Backlog sits in the title row, as in Library.

### Settings and servers

- One 680 column. Rows, icons, swatches and switches as iPhone.
- Theme swatches: five across, 50 high. Accent dots: 32, 14 apart.
- **App icon row**, between Accent and Library: iPhone's, 72 high. Icon 48, 14 gap, name
  and what it is, chevron. The whole row hovers and clicks.
- **App icon page**, top to bottom, 28 apart:

| Part | iPhone | Mac |
|---|---|---|
| Intro | `callout`, muted | "Pick how Shelf looks in the Dock while it’s open." |
| Large icon | 88 | 128, centered; name and line under it. 128 is the most the 264-pixel previews can fill sharply |
| Dark icon, Chill guy | Switch rows, 64 | Same |
| Style tiles | 4 across, 8 apart | 5 across, 8 apart, 18 between rows: the ten choices make two full rows |
| One tile | 68, name 12 under it | Same size, centered in its column |

- An icon tile does not lift on hover: its name goes 540. The chosen one has the 2 pt
  accent ring; keyboard focus draws outside it.
- **Reader**: the live preview stays at the top, 680 wide, at its own height.
- **Servers, People, Extensions, folders**: 680 rows. Folder covers use the Medium grid
  in a 1280 page.
- **QR code**: iPhone's size, on white in every theme, Copy link and Share link beneath it.

### Welcome

480 column, centered both ways in the window, with the iPhone's icon, words, choice
cards and alignment. Continue is full width at the foot of the column, 32 below what
it follows, not at the foot of the window.

## 8. Reader

The page fills the window in the page theme's own background, title bar included.
Page themes: Light, E-ink, Dim, Black.

### Page

| Page area | Text |
|---|---|
| Under 640 | 32 each side, starting 100 from the top so Back clears it |
| 640–1099 | One column, 640 at most, at least 72 each side, centered |
| 1100 and up, two pages on | Two columns, 560 at most, 96 between, at least 72 outside |
| 1100 and up, two pages off | One column, 640 |

| Margins setting | Narrow (what new readers get) | Normal | Wide |
|---|---|---|---|
| One page, most | 640 | 600 | 540 |
| Two pages, each at most | 560 | 520 | 480 |

The table above is for Narrow. On the Mac the setting changes the width of the text,
not the gap to the window's edge.

- Text starts 72 from the window's top and ends 96 from the bottom, so no bar covers
  a word. These do not change when the bars hide.
- No line, shadow or fold between two pages.
- Comment marks, highlights and picture styles: as iPhone.

### Bars

| Part | Place |
|---|---|
| Back | 20 from the left, 40 from the top: under the traffic lights |
| Running title | 13 / 500 muted, centered in the page area, 44 from the top |
| Progress card and ··· | 20 from the bottom, centered as a pair, 8 apart. Card 560 at most, at least 20 from the sides |
| Comment count | 20 from the page area's right edge, 44 from the top |
| Page-turn chevrons | Centered in the outer 72 on each side |

Bars fade in 0.2 s. They do not slide.

### Panels

| | Size | Place |
|---|---|---|
| Comments | 380, full height | Docked right. Page surface, 1 pt line at its left edge, square corners, no shadow |
| Chapters | 360 × 520 at most, radius 14 | 8 above the progress card, right edges aligned |
| Reading options | 248, radius 14 | 8 above ···, right edges aligned |
| GIFs | 340 × 400, radius 14 | 8 above the composer |

- Chapters, Reading options and GIFs: page surface, a 1 pt line, shadow black 18%,
  radius 24, y 10. No scrim.
- **Comments**: header 60 with "Comments", the count and ×; list; composer at the foot.
  Rows, replies and the "Next comments" divider as iPhone. ··· appears left of the
  heart on hover. No grabber. Content slides in over 0.25 s from the right.
- **Reading options** adds a "Two pages side by side" switch under Margins, dimmed when
  the page area is under 1100.

### Cards on the page

| | |
|---|---|
| End of a chapter | Centered, 360 wide: eyebrow "End of chapter 4", the next title (`section`), then a primary pill "Next: Chapter 5". Opening: the pill dims and shows its spinner. Not downloaded: `footnote` in the page's muted ink, then a washed Try again |
| Couldn't open | Centered, 360; Close is the primary pill |

### Comics

The page theme's background, as iPhone. One page fits the height, 0 inset;
two pages meet with no gap. Continuous strips are 800 at most, centered. Glass bars sit
over the art. Comments beside a comic scale the page to the room left.

## 9. Cards, dialogs and menus

| | Size | Look |
|---|---|---|
| Sheet | 480 wide, its own height, at most the window less 64 | `Token.card`, `sheetRadius` 20, padding 24, scrim, no grabber. Header: eyebrow and title left; × (28, muted) or Cancel right. Buttons at the foot, outside the part that scrolls |
| Dialog | 360 (was 420 at most) | As iPhone: radius 8, words centered, two buttons side by side |
| Dropdown | 228; 260 with second lines | As iPhone, opening at its button, 8 away, kept 12 inside the window. No page dim, for menus too: with a pointer they open too often |
| ··· and right-click menu | iPhone's widths | Each menu as on iPhone: icon tiles on a group tile's menu and the host's ··· on a group book, plain rows elsewhere, rules only where the iPhone has them. Rows 36; 52 with a second line. A tile is 28 in a 36 row (32 in 48 on iPhone), radius 8, icon 16. Right-click opens the same menu at the pointer |
| Photo and video viewer | The window | Black 92%, glass × at top left in Back's place |

Shadow for all but the viewer: black 18%, radius 24, y 10. On Dark and Dim add a 1 pt
`border` line, or the card disappears into the page. On E-reader: a 1 pt `rule` line,
no shadow.

Cards fade and grow from 98% in 0.18 s. Reduce Motion: fade only.

## 10. Dropping files

Over the whole page: the canvas at 92%; inset 16, a dashed
accent line (2 wide, 8 on, 6 off, radius 24); in the middle a 72 washed circle with
`tray.and.arrow.up`, "Drop to add to your library" (`section`) and "EPUB and CBZ"
(`subhead`, muted). Fades in 0.15 s.

## 11. Themes

| | Light | Dark | Dim | E-reader |
|---|---|---|---|---|
| Canvas, surface, ink | As iPhone | As iPhone | As iPhone | As iPhone |
| Washed button | Accent 10%, accent glyph | Accent 32%, ink glyph | As Dark | As Light |
| Hover | Ink 4% | Ink 7% | Ink 7% | Ink 6% |
| Cards | Shadow | Shadow and `border` line | Shadow and `border` line | `rule` line |
| Glass | System | System | System | Solid, `rule` line |
| Match app theme gives the page | Light | The dark page last chosen; Dim at first | Dim | E-ink |

## 12. Checks for a finished screen

1. Beside the iPhone screen, it is recognizable at once.
2. At 800, 1200 and 1700: nothing cut, no sideways scroll, edges line up.
3. In Light, Dark, Dim and E-reader.
4. Every control has hover, pressed and focus, and none moves the layout.
5. Glass only where section 5 lists it.
6. No literal color, font or size that a token covers.
