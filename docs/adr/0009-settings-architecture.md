# 9. Settings: two native columns, one page at a time

Date: 2026-12-24

## Status

Accepted. Settings no longer follow the theme, which replaces #70's plan for
Paper and Dial versions.

## Context

Settings had grown into one long page of a dozen hand-drawn sections, up to
three pages deep (Family › member › timetable), all built at once and watching
seven models. The wall iPad (A9, iPadOS 16) stalled 0.28–0.59 s on opening,
unlocking and editing (#134). The owner wants it simple, flat, native and fast,
with no accessibility work of its own.

What we measured (Release build, iPadOS 27 simulator on a Mac, ms to a first
drawn window, median of 12, two rounds; compare them only with each other):

| Page | ms |
|---|---|
| Old page, everything | 154 / 122 |
| Old hand-drawn controls, one area | 95 / 82 |
| Native `Form`, one area | 144 / 109 |
| Native `Form`, everything (lazy) | 170 / 117 |
| Native controls, everything, eager `VStack` | 201 / 228 |
| `Form` of 14 toggles | 84 / 116 |
| `Form` of 14 compact `DatePicker`s | 279 / 255 |
| Two columns: `NavigationSplitView` | 168 / 186 |
| Two columns: `HStack` | 140 / 151 |

On the wall iPad itself (#134, 2026-12-24, iPadOS 16.7, longest late frame in
ms, median of 3 or 4; made-up pages, except where it says a real one):

| Page | ms |
|---|---|
| Nothing but the switch | 54 |
| One row of text / nine | 62 / 98 |
| 3 sliders | 82 |
| 4 toggles | 112 |
| 3 menu `Picker`s | 117 |
| 2 compact `DatePicker`s | 145 |
| All of Screen's controls in a `Form` / a `VStack` | 239 / 176 |
| The same, a section a frame | 133 |
| The same, already built and only shown | 35 |
| Real, before #134's fix: Screen / a member / a timetable | 257 / 267 / 327 |

Nearly all of it is the system laying out its own controls, so the only lever is
how many are built in one frame.

So **native controls are not faster by themselves**. What costs is how much is
built at once and how much is drawn again on a change. We use native controls
because they are familiar, need no drawing code and follow iPadOS.

Apple's guidance (links below): few settings with good defaults; don't ask for
what the app can find out; task options belong on the task's screen; no more
than two levels in a sidebar; keep the sidebar shown and its selection marked;
menus rather than extra pages for a choice.

## Decision

### Structure

```
SettingsScreen            PIN pad, then
└ SettingsBrowser         an HStack, 290 pt | the rest
  ├ areas                 SettingsArea: Family, Calendar, Screen, Weather,
  │                       Home Assistant, General. Always shown, with Done.
  └ NavigationStack       the area's page (a Form)
      └ SettingsRoute     at most ONE page over it
```

1. **One page deep.** An area's page may open a `SettingsRoute`; a route's page
   opens nothing. If something needs a third level, give it a row on the area's
   page (as School Timetables has under Family). One exception (2026-12-25): a
   member's page also opens their timetable, because the owner looked for it
   there and didn't find it. The timetable has its own Save, and the member's
   draft waits underneath.
2. **At most seven areas.** A new feature joins an area; it gets one of its own
   only when it fits none and has three settings or more.
3. **No `NavigationSplitView`.** Slower to build, its sidebar button can't be
   removed on iPadOS 16 (`toolbar(removing:)` is iOS 17), and there are reports
   of it losing its state. The panel is always landscape: nothing collapses.
4. **Settings look the same in every theme**: system colours and fonts, light.

### Controls

| For | Use |
|---|---|
| On or off | `Toggle` |
| One of several | `Picker`, as the row's menu (the `Form` default) |
| Switching what the rows below show | segmented `Picker` |
| A level seen while dragged | `Slider`, dragged in local state, saved on release; its preview isn't `@Published` |
| An order | `.onMove`, with `.reorderButton(…)` on the page |
| A time or date | compact `DatePicker`; more than about four go behind a choice |
| Text | `TextField` with `.tappableField()`, so a tap anywhere in the row's height starts it |
| A fact | `LabeledContent` |
| An item with fields of its own | `NavigationLink(value: SettingsRoute…)` |

Nothing hand-drawn, except the PIN pad (the keyboard is slow to appear and its
digits are small) and the list of areas. No accessibility code of our own in
Settings: the system controls bring what they bring. A footer only where the
label isn't enough, two lines at most; how-tos go in `docs/`.

### Saving

- A row on an area's page **applies at once**.
- An item (member, timetable, countdown) is a **draft with Cancel and Save**:
  `.settingsEditor(…)`, and `isEditor` in its route. The areas and Done wait
  meanwhile, so a tap there can't lose it.

### Speed

1. Only the chosen area's page exists, and it is **built a part a frame**: use
   `SettingsForm(steps:)` instead of `Form` for anything over three rows or with
   a `DatePicker`. The first section comes at once, then a section, or a few
   rows of a list, at each step. Rows whose controls are swapped keep their
   place and get the new controls step by step: `rebuilding:` takes everything
   that swaps them, and whether a list that comes late is there.
2. The shell observes only the lock. `SettingsContext` is a plain class made
   when Settings opens; a page observes just the models it shows.
3. The panel under Settings is **held** (`Held` in `RootView`): a changed
   setting doesn't draw Home again under a page that covers it. It is drawn once
   after Settings opened and once after they closed, never in the same frame.
4. Rows are small, one per `ForEach` element, with no `AnyView`.
5. Lists from Home Assistant load in the page's `.task`, never before it shows.
   `.task`, `.onAppear` and `.onDisappear` go on the `Form`: on a `Section`
   they run for each row.
6. The log says `settings area …` and `settings page …` beside any `stall`.
   A change to Settings is checked against those on the wall iPad.

### Does it need a setting?

Ask in this order; the first yes ends it:

1. Does one default suit this household? Ship the default.
2. Can Hestia find it out (from Home Assistant, the calendar, the iPad)? Do.
3. Is it used daily, or does it change one screen? Put it on that screen.
4. Is it information or a how-to? Put it in `docs/`.
5. Otherwise a row in an existing area, a choice of a few rather than a number.

Development switches (#136) go at the end of General.

## What each setting became

| Setting | Now |
|---|---|
| Language, Change PIN | kept: General |
| Brightness, four levels | four: Glance and Active are the same page, so **In use** is one, with a dim level of its own at night (#140) |
| Night hours, screensaver time, camera, camera at night | kept: Screen |
| Theme with descriptions | kept as one row in Screen while Paper and Dial exist |
| Family members, their order | kept; order with **Reorder**, or by holding and dragging |
| Member's picture: emoji or 16 symbols | emoji only; a symbol chosen earlier stays until replaced |
| Member's calendars, shared calendars, colours (three places) | one list in Calendar: whose, and the colour if nobody's. A calendar has one owner; one that several people had says so until someone is chosen |
| "Use Automatic Colours" | **Automatic** in each calendar's colour menu |
| School timetable | kept, under Family; the two-week preview is two lines (Home shows the school week) |
| Countdowns | kept: Calendar |
| Weather source, entity, city | kept: Weather |
| **Weather screen**: Day line (default) or Columns | new (#148): first in Weather, a menu; #154 adds Living sky |
| **Warnings**: All levels (default), Orange and red, or Off; **Area** of Serbia, none at first | new (#155): in Weather, after the source. Hestia doesn't guess the area: no home place is needed for the weather, and a wrong one would hide a warning |
| **Effects**: All (default), Calm or Still | new (#151): second in Weather, a menu. How much should move all day is a matter of taste, and nothing tells Hestia |
| Home Assistant sign-in, buttons, dashboard | kept; the buttons are listed and ordered on the area's page |
| Browsing to-do lists | removed: members' pages show them. A list nobody has is in Home Assistant's dashboard |
| "Messages to Home" how-to | moved to the setup guide |

## Consequences

- A new setting is a row; a new item is a route and an editor. No layout code.
- Settings look like iPadOS, not like Hestia's Frame.
- A member's calendars are given on another page than the member's own.
- A page arrives over several frames, so its lower rows show a moment after the
  first ones. On the wall iPad that takes about half a second.
- #134's stalls are gone from the scripted run on the wall iPad (every page,
  each opened four times, then typing and saving; Release, 2026-12-24): no frame
  0.25 s or more late. Longest late frame in ms, median / worst:

  | Action | Before | After |
  |---|---|---|
  | Unlock | 178 / 245 | 91 / 150 |
  | Close Settings | 242 / 250 | 83 / 90 |
  | Open Family | 128 / 129 | 104 / 105 |
  | Open Calendar | 205 / 208 | 131 / 132 |
  | Open Screen | 257 / 280 | 129 / 138 |
  | Open Weather | 123 / 138 | 84 / 89 |
  | Open Home Assistant | 110 / 120 | 73 / 94 |
  | Open a member | 267 / 298 | 161 / 166 |
  | Open a new member | 244 / 262 | 147 / 168 |
  | Open a timetable | 327 / 357 | 182 / 188 |
  | Open a countdown | not measured | 239 / 244 |
  | Choose Buttons | not measured; 297 / 327 half-way | 173 / 178 |
  | Go back from a page | 100–112 / 114 | 99–127 / 130 |

  A countdown's page is the one still close to a stall.

## Sources

- HIG: [Settings](https://developer.apple.com/design/human-interface-guidelines/settings),
  [Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars),
  [Split views](https://developer.apple.com/design/human-interface-guidelines/split-views),
  [Pop-up buttons](https://developer.apple.com/design/human-interface-guidelines/pop-up-buttons),
  [Pickers](https://developer.apple.com/design/human-interface-guidelines/pickers)
- Apple: [ObservedObject](https://developer.apple.com/documentation/swiftui/observedobject),
  [Creating performant scrollable stacks](https://developer.apple.com/documentation/swiftui/creating-performant-scrollable-stacks),
  [Demystify SwiftUI performance](https://developer.apple.com/videos/play/wwdc2023/10160/)
- `NavigationSplitView` on iOS 16, developers' reports:
  [733472](https://developer.apple.com/forums/thread/733472),
  [743139](https://developer.apple.com/forums/thread/743139)
- Full research: `2026-12-24-settings-research.md` in the vault's Hestia specs.
