# CONTEXT.md

> Domain language and architecture orientation. Read by agents so names and tests
> match the project. Full v1 design: `~/Obsidian/Personal/Hestia/Specs/2026-12-08-hestia-v1-design.md`.

## What this is

Hestia: an iPadOS app for a wall-mounted iPad that shows clock, weather and the
family calendar, reacts to people in the room, and opens the Home Assistant
dashboard on demand. Swift, SwiftUI, iPadOS 16+, landscape.

## Domain glossary

- **Panel**: one wall-mounted iPad running Hestia.
- **Display state**: what the panel shows now. One of:
  - **Ambient**: nobody there; large clock + current weather, dim.
    On a holiday the local day picks a themed illustration below the clock.
    An active event in a selected EventKit Birthdays calendar takes precedence,
    then Orthodox Easter, fixed dates, then the final weekend of Maslenitsa.
    The tree and fireworks mark New Year and Old New Year. There is no
    Christmas illustration. No calendar permission is needed for public dates.
  - **Glance**: a person is seen; the agenda and the forecast (the **Home**
    page).
  - **Active**: someone touched the screen; navigable screens.
  - **Night**: during night hours; very dim clock, only a touch wakes it.

  Glance and Active are **unlocked**; Ambient and Night are the
  **screensaver**.
- **Night hours**: the configured time range for Night (default 23:00–07:00).
  Their start forces Night from any state; a touch still wakes it to Active.
  Hours changed in Settings that include the time darken the panel at once,
  except in Active, where Night waits for the lock timeout.
- **Panel commands**: what Home Assistant tells the panel through notifications
  to its mobile_app device: wake, sleep, night, day, brightness, reload. Any
  other notification text shows as a **banner** for 30 s. HA's `night` holds
  Night until night hours end; `day` ends Night until the next night hours.
  `reload` reloads the dashboard when it is open. A banner at night shows at
  Night's brightness and may be hard to read.
- **Lock timeout** (default 15 min): the unlocked panel goes straight to the
  screensaver that long after it was unlocked or last touched. The camera, a
  person leaving and a person staying don't change it. A touch on Glance makes
  it Active. Someone still there sees the screensaver briefly, then the camera
  unlocks it again.
- **Presence**: whether a person is in front of the panel, from sampled
  front-camera frames run through Vision person detection, on the device. The
  camera looks only on the screensaver; the Home Assistant presence sensor is
  on while the panel is unlocked.
  After capturing and checking a frame, the panel waits one second in
  Ambient or three seconds in Night when enabled. A dark frame extends
  either wait to ten seconds. One frame with a person is "person seen",
  two in a row without are "nobody seen". Dark frames count as nobody. Frames taken
  right after Hestia changes the brightness are ignored, so its own dimming
  never wakes it. Off (turned off in Settings, camera denied or missing):
  touch only, and the sensor stays off. At night the camera
  is off unless Settings › Screen › **Also at night** is on; then a person
  seen wakes Night into Glance.
- **Screen**: what Active shows: Today (the Glance agenda), Calendar (the
  **calendar views**), House. Picked from the **rail** (hidden until asked
  for); it returns to Today whenever Active ends.
- **Home**: Glance and Active's Today. A newspaper page (#105), laid out
  the same in every **theme**. The header, a quarter of the screen, is the
  **header scene**, which runs out into the paper: over it the clock on the
  left; the temperature, warm from 15 °C and cool below, with the weather note,
  condition, high, low and feels in the middle, and under the temperature the
  **windsock** with the strongest wind; Everyone and the members on the
  right, each on their own pill (`HomePeople`). The date row, the only
  place that says which day it is, sits on the header's lower edge: ‹, "Today,
  Tuesday, 22 December", › and **Now** (↩ Today away from today). Under it the
  **time scale** with the **forecast** on it, or, with the scale put away, the
  compact forecast of the day shown; then the agenda card, headed by whose
  plans they are (**reading context**): what is left of the day
  in the date row, and no other day's. Another day than today shows whole, what
  is over included.
  At 1024 × 768 seven ordinary rows show whole, also
  under the school line and a three-member family's lanes. A shorter day's rows
  are taller, up to half as tall again, with larger words, and so are the school
  week's; a card with the column beside to itself grows its content too (the
  days left, a row a lesson), so none stands mostly blank. Each row has the
  time (ALL DAY, NOW in red), the person's initial in a colour disc (a star for
  Everyone), the title and, where it fits, the place. The event on now or next
  today is lit and says how soon ("In 2 h", "Now, 20 min left"), others on now
  more faintly; with nothing
  left the card opens with "Nothing more today" or "Nothing planned today".
  Beside the agenda, about 60:40, a column
  with **Countdown** (the nearest countdown still to come, a tap shows the
  next), Home Assistant's messages (each until **Done**; those that don't fit
  are counted) or a picked child's chores, and the **next school day** at the
  foot; with none of them the agenda takes
  the whole width. There is no media (now playing) card: the owner doesn't want
  one. The chores card on Home is **Chores this week** (#110): the
  list as it is now, "1/3" done beside the name (only while the list is live),
  why it can't be ticked above the rows, and rows small enough that three show
  above the next school day. A long list scrolls in the card. A day of another
  Monday-to-Sunday week doesn't change the list, and the card says it is the
  current week's. Chores are never in the agenda.
  A member's button (`HomePeople`), linked to a Home Assistant person or not
  (none without members), has their picture in their colour and their name,
  where they are when linked (Home, Away or the zone, small under the name;
  nothing when HA doesn't know, and no room for it with five to eight
  members), and for a big & simple member with a list a number on the picture
  for the chores left, or a tick when all are done, counted only while the
  list is live. A tap, from Glance too, shows only their calendars,
  a long press opens their **person page** over Home (HOME still marked); it closes with its
  ×, any rail item, and whenever Active ends. The places follow the persons
  live over the buttons' WebSocket for as long as the panel is signed in (not
  only while Home shows, so a walk-by never resubscribes), stop for good when
  HA refuses the sign-in twice, and show nothing while signed out or once the
  link has been down for five minutes. Every member's to-do list is followed
  the same way, from `RootView`.
  Layout logic is `HomeLayout` in HestiaKit; the members' is `Family.tiles`.
  Paper and Dial differ in the look only (**Theme**). In Paper the header scene
  ends on the city's bank and the date row stands under it, not across its edge.
- **Reading context** (#107, `ReadingContext` in HestiaKit): whose plans and
  which day is shown, shared by Home and Calendar and kept in
  `DisplayModel`. Another person keeps the day; another day, screen or
  Calendar view keeps the person. Calendar's page is the one that holds the
  day, and paging it moves the day by a page. The person ends with a second
  tap, Everyone, or when Settings removes them; the day with Now / ↩ Today,
  which keeps the person; both when Active ends. Today follows the clock past
  midnight, while a picked day stays put. A person's own view (Home,
  Calendar, their page) holds **only the calendars that are theirs**: one that
  is also shared counts as theirs, and a shared-only or unassigned one shows
  once, under Everyone, since a shared calendar can't say who takes part. The
  clock and the header's weather never follow it.
  While the time scale has been moved it also holds the instant under the
  cursor (`moment`) and the row a tap chose (`selected`); any other way of
  picking a day drops both, another person keeps them.
- **Time scale** (#112): the strip under Home's date row. The hours, each
  midnight and the plans with a time, in proportion, on one axis that slides
  under a red **cursor** fixed in the middle, from one edge of the page to the
  other, past the cards' margins; the real time has its own small
  dark marker. Live it follows the clock. A drag moves the time read, through midnight
  either way. While the strip is dragged or flicked only it and the date heading
  move; the school day, the agenda and the cards change once, when it comes to
  rest, so that the wall's iPad keeps up (#118). While it rests, the strip draws a
  week each side of the day read, one day at a time, so that a midnight crossed
  draws nothing; a flick past them draws as it goes. Days not loaded yet have no
  track until then. An arrow or another person taken while it still moves
  starts from the day the date shows. Opening the menu ends the movement where
  it stands; a scale that leaves the page while it still moves drops the
  movement, and the page stays where it was. A tap on a bar
  chooses its event, and a tap on an agenda row centres its start. The agenda
  lights the event on at the cursor (others on at the same time more faintly),
  else the next one, else says "Nothing later this day" (when the **coverage**
  is confirmed). Only the days beside
  the one read are named; ALL DAY plans stay in the agenda; a day whose
  calendars aren't all known has no track under its lane. Glance shows it standing still.
  Its bars lie in **lanes**.
  The rail's ruler hides and shows it, kept on the iPad (`home.timeScale`).
  `TimeAxis` in HestiaKit turns instants into points by elapsed time, 30 hours
  across, so a day of 23 or 25 hours is that long; whatever else is drawn over
  the hours uses the same axis. `HomeTimeline` is the days and bars on it,
  `HomeFocus` the row lit.
- **Lanes** (#113): under Everyone, with family members, the time scale has a
  lane for each of them and one for the **household**, all on the one axis, each
  named at its left end, the words on the lane's own track with the bars fading
  out before them; a picked person, or a household without members, has
  one unnamed lane. On an opened day, another person keeps the time the scale
  stands at. A member's lane holds the calendars that are theirs (one
  two members claim is in both) and their school; the household's holds the
  shared-only and unassigned calendars, once, and is left out when there is no
  such calendar. Nobody's attendance is guessed. School is a faint bar from
  first bell to last, breaks included, with the lessons on it; a tap chooses a
  lesson, never the whole day. Overlaps share the height of their own lane. To-do
  items never enter a lane. A lane whose own plans aren't confirmed for a day
  has no track there (only its hours and what bars it has, no line of its own),
  with the coverage line's mark beside its name; the one unnamed lane has the
  missing track and the agenda's coverage line. A blank stretch
  is a gap in recorded plans, not a promise that anyone is free; VoiceOver
  reads each named lane, with its all-day plans, or "Nothing recorded". Lanes get thinner as they grow (28 to 14 pt), so the
  agenda stays on the page with eight members.
- **Forecast on Home** (#116, `HomeForecastTrack` in HestiaKit): the source's
  hours on the time scale's axis, over the bars: every other hour (the odd
  ones, clear of midnight; every time of a source that skips hours) named over
  its symbol with the temperature under it, a thin warm temperature line that
  breaks where hours are missing, and soft blue over the hours rain or snow is
  expected. A stretch without a forecast (past days, beyond the source's
  hours) stays blank and says "No forecast"; the weather now never fills it. Left of
  now are the **past hours**, as earlier reports told them. A
  tap on it opens the **Weather screen**. With the scale put away, today shows
  its next twelve hours and another day its own twelve two-hour columns, an
  uncovered one holding only its time. With no weather at all there is no
  forecast. Live conditions in the header don't follow the day shown.
- **Countdown**: a title, a calendar day (no time, no time zone) and an optional
  emoji, set in Settings › Calendar and kept in Panel settings. Days left
  count calendar days in the iPad's time zone; the day itself reads TODAY and
  past ones hide. An explicit emoji wins. Otherwise a whole holiday name in
  English, Russian or Serbian can supply the theme’s holiday picture, even
  if the household picked a different date. This does not create countdowns.
  See `Countdowns.upcoming` and `Countdown.holidayPicture` in HestiaKit.
- **Rail**: the navigation column of Active (#106), the same in every theme: icons only,
  about 6 % of the width, down the **right** edge and shut when Active starts:
  HOME (Today), CALENDAR, HOUSE (House), then SETUP (Settings) and Hide (›) at
  the foot. Later items (`RailAction`: the **time scale**, the **school week**)
  show only when there is something behind them. The school week is marked in
  place of HOME while it is on screen; the time scale, a part of Home, only has
  its icon in teal. A round **menu button** at the bottom right
  opens it, on Glance too (that touch wakes the panel and opens it), as does a
  swipe inward from the rightmost 16 pt (`RailSwipe`; a mostly vertical drag is
  a scroll). Hide or a swipe outward on the rail shuts it. It stays open across
  screens and is shut again whenever Active ends. Opening it changes only the
  width: the screen, person, day and scroll position stay. While shut, the
  screen has the whole width, and what lies under the button keeps room for it;
  the Weather screen hides the button.
  Weather has no item: it opens over Home.
- **Weather screen**: the forecast over Home, opened by a tap on the weather on
  Active's Today (or HA's `wake` with screen `weather`), with HOME still marked;
  closed with × or a rail item, and whenever Active ends. Settings › Weather ›
  **Weather screen** chooses its form (`WeatherScreenStyle`): **Day line** (the
  default), **Living sky** or **Columns**; a value this build doesn't know gives
  Day line. All are in every theme each in its own look: a theme changed in Settings shows the next time
  it opens.
- **Day line** (#146, `WeatherTimeline` in HestiaKit): one day at a time as a
  temperature line with precipitation bars and wind speed on the same time
  axis, and six days as cards. Speeds are labelled every third hour when
  available. The header keeps gusts when supplied, and an hour without one says
  its wind. A complete series of
  precipitation probabilities with a nonzero chance uses a percentage scale.
  With partial probabilities, use amounts and a peak label if supplied.
  When only probabilities are available, leave unknown intervals blank.
  Today is the 24 hours from the hour underway, another day midnight to
  midnight. A handle dragged along the line chooses an instant, in steps of ten
  minutes; the sky and the reading above show that instant, and a tap on Today
  goes back to now. Every figure has one place. A day the source gives fewer
  than six hours of shows its summary instead of a line (the owner's Home
  Assistant entity gives hours for 48 h only); missing hours are a
  gap that says "No forecast", never a guess, and a sunrise or sunset worked out
  from another day's is drawn without a time. Frame and Paper show the city
  behind the reading,
  fading into the theme’s paper under the text. Dial keeps the soft light on
  its dark page. Paper has rules where the others have cards, a
  thin line and a heavy rule over the chosen day; Dial a thick line. The
  **windsock** stands by the gusts.
- **Windsock** (#149, `Windsock` in HestiaKit, `WindsockView`): a small sock that
  stands by a wind figure, on every theme's Home and Weather screen, and never in
  the landscape. Each of its five stripes stands for another 1.5 m/s; from
  7.7 m/s it is straight. It swings between the wind and the gusts, and streams
  the way the wind blows as seen looking south. A tap on it says the wind, the
  gusts and where the wind comes from, as far as the source says; on Glance the
  first touch only wakes the panel. Its frames are drawn once
  per wind, in the theme's colours.
- **Weather note**: the serif lines on Frame's Ambient and Home: what to wear
  and take, when rain or snow starts, stops or changes, and strong wind or a
  clear change of temperature, over the next 12 hours. It promises nothing
  the report doesn't cover: missing hours aren't dry, missing wind isn't calm,
  and an old report is called out of date. Rules: `docs/weather-advice.md`.
- **Columns** (#148): the weather now on one line, and six days as columns with
  a bar from high to low on one scale. A tap opens a day and closes the other:
  its sky (now, or at noon), and its **parts** with the sky, a temperature (the
  high of a morning or afternoon, the low of an evening or night), when rain or
  snow comes and how much, strong wind and what to wear. A tap on a part shows
  its hours. A day with fewer than six hours known shows its summary.
  A source without daily forecasts gets its bars from the hours, for the days
  whose hours are all known (`Day.outline`).
- **Living sky** (#154, `LivingSky.swift` in HestiaKit and the app): the whole
  screen is the header scene over the city, at the instant shown. The sun, or the
  Moon while it is up at night, is the **handle** of the time: it moves along by
  time and up and down on a soft arc (`SkyBody`), with no line drawn for its way,
  and sets and rises behind the city; while neither is up it is a plain knob.
  Kula Belgrade is higher than they get, so the arrows beside them fade there.
  Under the city lies the **river** (#174): Frame's own, and in Paper, whose Home
  has none, a few engraved lines (`PaperHomeArt.water`). Under it is the day's **graph** (#171): the temperature as a smooth line
  with a figure at every third hour, what falls as bars by the hour with their
  figures (millimetres, or the chance where the source gives no amount; the unit
  once for the row, crowded figures on two rows), the hours, warnings' bands and
  a **mark** on the line at the chosen time. The **pointer** (#174) is the mark,
  a line down from it through the bars, and the time in a dark capsule between
  the bars' figures and the hours: Home's cursor upside down, in the graph's ink.
  It is a small layer that moves (`LivingPointer`); the graph isn't drawn again.
  So the line at the top says only Now, Today or the day; a day without hours,
  which has no pointer, and Dial say the time there. A day whose hours are all dry says
  so in the bars' place; hours the source says nothing about are not called dry.
  While the current reading says something falls, the hour underway is not dry.
  The graph names what falls, so the reading above doesn't. A finger on the
  graph moves the time too. On the right are six days with bars on one scale.
  Dial has no city and no graph here: the handle goes round a ring of 24 hours by the
  clock (`DayRing`, midnight on top), both ways and over the day's end, with arcs for daylight, rain, snow and
  warnings, each rain or snow arc with its wettest hour's figure, and the reading
  stands inside. **24 hours** plays the day once, in ten seconds;
  a touch, the end of the day or closing the screen stops it. A finger across the
  empty sky makes a gust, unless Effects are Still. A tap on the Moon tells about it. A day without
  hours shows its summary, with no handle and nothing to play. Its pictures have
  their own scales (`LivingStage`): soft clouds and fog have fewer pixels than
  points, and rain and lines repeat downwards.
- **Warning** (#155, ADR 0010, `WeatherWarning` in HestiaKit): an official
  warning of Serbia's weather service for the chosen **area**, read from
  MeteoAlarm. It has a **level** (yellow, orange or red), a **kind** (wind,
  snow, fog…), its hours and the service's own words. Level, kind and hours are
  in the app's language; the words are shown as issued, in English for an
  English app and in Serbian, Latin script, for a Russian one. A later message
  about a warning takes its place; one that is over goes with the next minute,
  without a new reading. The worst comes first, then the soonest.
  - The **warning sign**, a triangle in the level's colour, stands beside the
    weather on Home while a warning holds or starts within three hours, on a
    day's card or column that a warning touches, and in the strip.
  - The **warning strip** is on every weather screen while there are warnings:
    the open day's worst one, or else the worst of all, when, and how many more
    there are on any day. A tap opens the **warning sheet**
    with all of them, what to do and who issued them. On Day line the hours of a
    warning are tinted in the graph as well, the worst one's where several meet.
  - No warnings to show never says "no warnings": the panel may not know. When
    a reading failed, Settings says so, with the time of the last good one.
- **Day period**: 06–12, 12–18, 18–24 or 00–06 (morning, afternoon, evening,
  overnight). A day's parts (`WeatherTimeline.parts`, `WeatherPeriod`) are its
  morning, afternoon, evening and the night after it; today leaves out the ones
  already over and, before 06, begins with the night underway. A part speaks
  only for the hours it knows, and says which; without any it says "No
  forecast". Its advice is the weather note's rules over its own hours.
- **House**: the Home Assistant screen: the entities chosen in Settings as
  cards in a section per Home Assistant **area** (an entity's own area, else its
  device's), in HA's order of areas, with **Other** for those without one; a
  section takes one column per four cards. A card's fill turns warm when it is
  on; climate and numeric sensors show a big number. Its Buttons / Dashboard
  switch opens the dashboard. Each theme has its own look (`HouseLook`); only
  the dashboard's page keeps Home Assistant's.
- **Theme**: a whole look for every screen: colours, type, shapes and the
  drawing of the sky. Home, the Calendar and the rail have **Frame's layout** in
  every theme and take the rest from `PageLook`; a new part of them is built
  once and must be looked at in all three. Every page has the same side margin
  (`PageLook.margin`), a control the same face (`controlFace`: a card with a thin
  edge, filled in the theme's own colour when chosen) and what opens over a page
  the same × (`CloseButton`). **Frame** (default: a newspaper page
  in warm paper, dark ink and teal actions; bundled Oswald figures, Bitter
  headings and Golos Text; cards), **Paper** (quiet editorial: serif clock,
  rules in place of cards, square corners, an event as a tint with a thin mark
  of its colour) and **Dial** (soft dark cards, pills, SF Rounded, rings round
  the members' pictures and the countdown). Chosen in Settings › Screen and
  applied at once. Ambient's full-screen Belgrade scene follows Home's
  weather effects and pauses under Settings, in the background, with
  Reduce Motion or in Low Power Mode. Frame and Paper put the clock above
  the waterfront and the next event below it. Frame adds the weather note.
  Dial darkens the panorama and puts the weather inside its 24-hour ring.
  Night keeps a dim clock in each theme. The Weather screen has
  `WeatherLook`, and Settings are the system's.
  Layout logic shared by the themes lives in HestiaKit.
- **Calendar views** (`CalendarMode`), the same in every theme: **Day** and **3 days** (from the day shown,
  paged by one or three days), **Week** and **Month**, all but Month on one
  time grid. The view last chosen
  is kept; Agenda, which Paper and Dial once had, opens as Week. A tapped event opens
  the read-only **event card**: whose it is, the title, the day and times, the
  place, and Close. A tapped stack, or "+ N more" over a time grid, lists its
  events first. Hestia never adds, edits or deletes events.
- **Header scene** (#115): Belgrade behind the header of Home, drawn by
  Hestia itself: the Belgrade Waterfront (#174: Kula Belgrade, its upper part
  turned against the foot, residential towers and the long low mall), the Ada
  Bridge and the fortress with Pobednik over the river. The tower is the city's
  highest: on Home it stands in the gap between the clock and the weather, which
  Frame's and Dial's header keeps free for it (in Paper under the weather's words), and no tree, smoke or lamp stands before
  it. It shows now, whatever day is browsed, and is decoration: no place
  name, hidden from VoiceOver. `HeaderScene` (HestiaKit) decides what it shows.
  Its **light** is dawn (30 min before the sunrise to 40 min after), day, dusk
  (40 min before the sunset to 30 min after) or night, by the source's sunrise
  and sunset (Apple Weather's days; Home Assistant's `sun.sun`, whose next
  sunrise and sunset also stand for the day before and after). Without them it
  is day or night by the source's word, never dawn or dusk; without that it is
  **unknown**, a pale sky without sun or stars. Clouds follow the reported cover
  within what the condition's name allows, or the condition's usual cover; the
  wind sets their speed, and strong wind (the weather note's rule) adds gusts.
  Clouds, gusts, rain and snow go where the wind goes, as seen looking south, the
  way the sun crosses from the left: an easterly takes them right, a westerly
  left. Without a direction, or with one along the line of sight, they go right.
  Rain, snow, hail, lightning and fog come only from the condition, and each
  kind looks its own (#150). **Sleet** is rain and snow together, each at its
  pace. **Hail** is stones among the rain that bounce once off the quay (Paper's
  ground), faint high up behind the words. **Fog** is a veil with
  banks that drift slowly with the wind. A **thunderstorm**, with rain, and
  **lightning**, without, have a bolt in the Moon's room (the Moon gives way), between the weather
  and the people, and one flash of at most a fifth, about every 10 s and never
  regular. Under Reduce Motion or Low Power Mode the bolt stands and nothing
  flashes; while Home is covered there is none. Paper engraves these in ink and
  Dial shows them as light. The scene also has a **landscape** (below). A reading 40 minutes old
  gives way to the forecast's hour underway, else the sky is plain. At night
  the **Moon** stands in it. The text over it is light at night
  and dark otherwise.
  **Dial's Home** (#153) has the same scene as light on dark, and
  nothing falls below the header: warm by day, blue at night and in rain. Frame's
  city stands in it after dark at any hour, in Dial's own colours with its lights
  on, dimmer by day (`HeaderPalette(onDial:)`), with trees, smoke and lying snow;
  the river runs out into the page. Its words come first: rain
  and snow are half as strong there as on the weather screen, and hailstones are
  faint down to where the words end.
  **Paper**'s Home has the scene too (#152), in its own drawing: the sky of
  Paper's weather screen, and the city engraved at the foot of the
  header, with trees and smoke of its own (`PaperHomeArt`). The sun, the Moon and
  the bolt stand between the words and the people. The sky is soft enough
  to read over and as strong behind the words as beside them. A little of the
  river shows between the bank and the date; hail bounces off the bank, and fog
  fades the city. Day line has the same city, drawn to end
  under its words, and there the river runs on behind the graph and the days to
  reeds on the near bank (`PaperRiver`).
- **Landscape** (#151, `Landscape` in HestiaKit): what the season, the cold and
  the wind do to the scene. HestiaKit decides; a theme only draws. The **season**
  goes by the Gregorian month, turned round south of the equator: summer (March
  to August), autumn (September to November), winter. The wind it goes by is the
  mean one, or 0.6 of the gust where that says more. On Home, where the city is:
  **trees** on the bank, green, russet or bare, lean and sway with it; **smoke**
  rises from three chimneys below 9° and lies down in the wind; **lying snow**
  whitens the bank and the roofs when 1 mm or more fell as snow in the last two
  days and it is no warmer than 1.5°. In every sky, from 5 m/s, one thing
  **flies**: leaves in autumn, petals in summer, fewer in rain and none in a
  downpour, hail or snow; over lying snow, in any month, only snow drifting low.
  Wind alone never looks like snowfall: without lying snow a windy winter day has
  nothing in the air. What flies is faint behind the words. The wind and snow
  thresholds are guesses to tune, all in `Landscape`.
- **Past hours** (#151, `WeatherReport.past`): the hours gone by, each with the
  snow that fell and, for Home's strip, what was told of it, taken from the report before at every refresh and kept with the
  last one: two days at most, only of the same place, and no hour forecast more
  than a day ahead. Without them there is no lying snow.
- **Effects** (#151, `WeatherEffects`): Settings › Weather, for Home and the
  weather screens. **All**; **Calm**, without the landscape, the bolt and the
  flash (clouds, rain and snow go on moving); **Still**, the whole picture
  standing, the windsock too.
- **Moon** (#117, `MoonPhase` in HestiaKit): the phase from the instant alone,
  by the largest terms of Meeus's low-precision series (no service, no place).
  The tests check its name and lit share at the US Naval Observatory's principal
  phases; no screen shows a phase's date. A silver lit part on a
  dark disc, on the right while waxing and on the left while waning (as seen
  from north of the equator, not tilted by latitude or hour). On every
  theme's Home and Weather screen, in its own drawing.
  In the sky of the header scene and the Weather screen (#149) it stands at night
  while it is above the horizon at the weather's place: higher as it climbs, from
  left to right, in a room of its own beside the people or the close button. A
  thin cover dims it; an overcast sky, rain, snow, fog and lightning hide it. A tap says the
  phase and how much is lit. `MoonPosition` works out its height and bearing
  from the report's place (rise and set times checked against JPL Horizons).
  Without a place (a report kept by an older Hestia, or a source that
  gives none) there is no Moon in the sky. The report
  keeps the place in whole degrees only, never the home's own, and never logs it.
  Each night hour of the forecast, above the time scale's lanes and in the
  compact strip, has the phase of its own date behind its clouds or rain; day hours have none, and nor does an
  unknown sky, which draws nothing. An hour whose source
  says nothing about daylight takes it from the report's sunrise and sunset.
- **Motion**: light, for the 2 GB wall iPad: only a change in what is shown
  starts an animation. The weather scene, windsock and holiday details loop (Living sky's
  24 hours and gust run only while asked for): Core Animation moves pictures drawn once, at 10 to 30 frames a second,
  and they stand still under Reduce Motion, in Low Power Mode, with Effects on Still, and whenever Home
  is covered, left or not in front. Display states cross-fade (0.6 s, into
  Night 1.5 s); Active's screens and the calendar views cross-fade
  (0.25 s); Calendar pages slide the way the dates run. Live details: clock
  digits roll, the line for now glides, new events fade in. Reduce Motion turns
  slides into fades and switches the live details off.
- **Dashboard**: the Home Assistant web frontend in a web view (optional).
- **Settings**: the system's own look in every theme, opened from the rail's
  SETUP, behind a PIN (4–8 digits, chosen on first open, Keychain only; five
  tries, then a lock from 1 to 15 minutes). It closes and locks when the
  display leaves Active. How it is built, and where a new setting goes: ADR
  0009. **Areas** on the left (Family, Calendar, Screen, Weather, Home
  Assistant, General), one area's page on the right, and at most one page over
  it (a member's also opens their timetable). A row applies at once; a member, a
  timetable or a countdown is a draft until Save. Brightness has four levels: in use (Glance and Active) by day
  and, dimmer, at night (night hours, or HA's `night`), the screensaver, and the
  Night screen, previewed live while a slider is dragged. Language is
  **System** (the iPad's), English or Russian; it applies to every string and
  format at once, and the region, so the 12-/24-hour clock, units and first
  weekday, stays the iPad's. Kept in **Panel settings** (`PanelSettings` in
  HestiaKit, UserDefaults); the PIN stays in the Keychain. A forgotten PIN:
  delete Hestia and install it again, which clears the PIN and the panel
  settings (only the supervising Mac can do that on a locked-down iPad).
- **Family calendars**: Home Assistant's `calendar.*` entities, read over the
  HA link (ADR 0008). Without HA, Hestia shows the iPad's own calendars
  (EventKit). No family member's account is added to the iPad. Home's
  events from HA's last good read are **kept** on the iPad (a file left out
  of backups, deleted on signing out of HA) and shown at launch until the
  first read replaces them; kept events never mark a day free.
- **Coverage**: how far the days on a screen can be trusted to show every plan
  (#111, `ScheduleCoverage` in HestiaKit). A calendar is **confirmed** for days
  it was read for in the last 15 minutes with no failed read since (the iPad's
  own report their changes, so theirs don't age), **checking** before the first
  read, **old** when only earlier events are at hand (kept, or standing in for
  a calendar that failed; "as of" is when it was last read, never when the kept
  file was written), **partial** when it wasn't read for all the days or an
  event of its answer was malformed, and **missing** when nothing was read for
  them or HA doesn't list a calendar the family uses. A read cut short because
  its screen was left counts for nothing. "Nothing planned", "Nothing more
  today" and "Nothing later this day" show only when every calendar the screen shows is confirmed; otherwise
  the screen names whose plans are missing or from when they are. A name filter
  and a person page count only the calendars they show. Plans known apart from
  the calendars (the school timetable) join as their own part and never vouch
  for a calendar.
- **To-do list**: a Home Assistant `todo` entity, followed live over the HA
  link. Anyone at the panel can tick an item done or open it again
  (`todo.update_item`): the tick shows at once and is rolled back if HA
  refuses it. Item text is never logged. Use lists whose integration pushes
  changes: **Local To-do** (one per family member) or **Shopping List**. HA
  polls CalDAV (iCloud) lists, so a change made on a phone shows late, and an
  iCloud Reminders list that has been upgraded can't be read over CalDAV at all
  (the owner's `todo.family` is such a frozen copy).
- **Family member**: one person of the household: a name, a colour (a
  palette colour that their Home Assistant calendars take too; the iPad's own
  keep theirs), a picture (an emoji or an SF
  Symbol), the calendars that are theirs, a to-do list, a page layout
  (standard, or **big & simple** for a child) and a Home Assistant `person.*`
  for where they are on Home (names and zones are never logged either). Set in Settings › Family,
  behind the PIN, and kept in the panel settings; names are never logged.
  Each member has a **chip** on the Calendar screen: a tap
  filters the calendar views to their calendars, a second tap shows
  everyone, and the filter ends when Active ends. A long press on their chip,
  or on their name on Home, opens their
  **person page**: today and, beside it, the next days from their calendars,
  and their to-do list, tickable, each on a card. Big & simple shows two days, only their own events
  and nothing already over (their lessons too), in larger type, under a first card with what is
  on now or next in words a child reads ("in 2 hours", "tomorrow at 19:00";
  `ChildWhen` in HestiaKit).
  On big & simple the to-do list is **chores**: a progress bar (done ÷ all
  items) and a short celebration when the last open one is ticked (a still
  card under Reduce Motion), both in the member's colour; the whole row
  ticks, and a second tap opens it again. A list on the standard page is a
  plain to-do list, and Settings says so. A chore's schedule line (its HA description) is
  never read or shown; Home Assistant reopens the done chores
  (`docs/chores.md`).
  **Stars** (#65): each chore ticked earns a star toward one **goal** (a number
  of stars and a reward) a parent sets in Home Assistant. HA banks the day's
  ticked chores into a counter at 04:00; the panel adds the chores ticked since
  (`ChoreStars`, `StarHelpers` in HestiaKit). Helpers are found by the list's
  name: `counter.<name>_stars`, `input_number.<name>_star_goal`,
  `input_text.<name>_star_reward` and `input_button.<name>_reward_given`, pressed
  when the reward is given: HA resets the counter, and today's stars count from
  the press.
- **Time together**: from Everyone on Active Home, compare two or more
  members on the displayed day. The side card lists gaps in recorded plans
  of at least 30, 60 or 90 minutes until 21:00, starting now today or at
  08:00 on future days. Past days have no future gaps. Household plans
  (including unassigned calendars) with a time and selected members' plans,
  all-day ones too, block time; a household all-day entry (a reminder, a
  holiday) doesn't. No suggestions
  with incomplete coverage or a selected member without a schedule.
  A triangle marks a personal appointment that overlaps school or another
  appointment for the same person. Household events imply no particular
  attendee. The comparison changes neither the calendar nor the agenda filter.
  Home Assistant's newest message stays above the card, the rest counted.
- **School walk**: ten minutes before the first actual lesson through
  dismissal, including breaks. This interval blocks suggestions. The school
  line adds the departure time until it passes and the forecast at each
  upcoming endpoint when fresh and covered. A missing hour stays blank.
- **School timetable**: a student's lessons, set in Settings › Family ›
  School Timetables (a member's page opens it too) and kept in the panel settings by member ID, so a new name,
  colour or order never moves it and removing the member removes it. One grid
  per **shift** (first, second): up to 12 lessons with their times, and a
  subject (or none) on each day, Monday to Friday. An owner picks a **known
  week** and its shift; the weeks alternate from it both ways, counted in
  calendar days, whatever the clock changes, New Year or week 53 do. Moving to
  another known week keeps the rotation; only its shift corrects it. A
  timetable with a problem (a lesson without a subject, times that overlap or
  run backwards) is refused and the saved one stays. Turned off, it is kept
  but not used. Weekends have no lessons. A Hestia too old to know timetables or
  their holidays drops them on its next settings save.
  Lessons are never logged and never leave the iPad. `SchoolTimetable` in
  HestiaKit.
- **Holidays** (`SchoolHoliday`): a timetable's days off, up to 20 stretches from
  a first day to a last, with a name or without. An owner enters them on the
  timetable's page; no school calendar is read. A day in one has no lessons: Home
  and the school week show the holiday's name instead ("Holidays" without one),
  and the next school day is the first after it. The shifts go on alternating by
  the calendar meanwhile: a school that starts again with the other one is put
  right with the known week.
- **Lesson** (#109): a timetable's row on a dated day, shown on
  Home and the person page (the Calendar holds the calendars' events alone). It
  joins the events on the way to the screen as a `CalendarEvent` with a
  `SchoolMark`, so it is never in `CalendarModel`, the kept file, Home
  Assistant or EventKit. Its ID is the student, the date and the row: both
  halves of a double lesson are their own. A row has its subject's
  icon (`SchoolSubject`: found from the name in Russian, Serbian or English, a
  book when it isn't known; the school week shows it too) in the student's
  disc and "Lesson 3" ("Mila · Lesson 3" under Everyone; the big & simple
  person page shows the icon alone and speaks the number); the number is its
  place in the shift, so a day may start with lesson 2. Home's day has its
  lessons one by one, among the appointments; the days listed after it have one
  **School** row a student, first bell to last. Over them, a line says the
  day's shift and times. Lessons need no calendar: with the calendars off or
  unread they stay, under the coverage line, and a student without a calendar
  has a day that can be called free.
- **Next school day** (#109, `HomeSchool`): the card at the foot of Home's
  side column, one per student in view: the first day after the one shown with
  lessons (weekends, blank days and holidays are skipped, the shift may change), with its date, shift, times and every subject in order. A tap
  opens that day; on Glance the waking touch does (`GlanceTarget`).
- **School week** (#109): Monday to Friday in place of Home's day, a table a
  student with the lessons' times. The rail's action opens it from any screen
  and closes it again. The date row's arrows move it by a week, so the shift
  changes; a weekday opens that day. Today and HOME close it, and so do the
  Calendar, the house and a person or family without a timetable:
  `ReadingContext.showsSchoolWeek`, which only its own methods set. None of
  the school parts show without a timetable that is on and has a lesson.
- **Shared calendars**: the calendars the whole family shares (Семья, Дом),
  marked **Everyone** in Settings › Calendar, where each calendar has one owner:
  a member, everyone or no one. They show under Everyone only
  (**reading context**). Calendars that are neither the member's nor shared
  are hidden.
- **HA link**: optional connection to Home Assistant as a mobile_app device that
  reports battery, charging, presence and display state. Notifications reach it
  only while Hestia is in front: those sent while it is closed are lost. Signing
  out leaves the device in Home Assistant, where the owner deletes it.
- **Lockdown**: keeping the iPad in Hestia: Single App Mode on a supervised iPad
  (recommended) or Guided Access.

## Architecture orientation

- `Hestia/` (app target): SwiftUI screens, app wiring, and thin adapters over
  Apple frameworks (camera, EventKit, WeatherKit, battery, Keychain, web auth,
  WKWebView).
- `HestiaKit/` (Swift package, no UIKit): display state machine and night
  schedule, presence policy, calendar and weather models and layout logic, HA
  client (OAuth tokens, mobile_app registration, sensor payloads). Defines the
  protocols the app's adapters implement, so logic is tested with fakes.
- `docs/design/app-icon.svg`: the source of the app icon, a sun clock (the owner
  chose it, and wanted no fire in a house).

Data flow: adapters produce inputs (person seen, touch, clock, events, weather,
battery) → HestiaKit computes display state and view models → SwiftUI renders;
the HA client sends sensor updates when inputs change.

## External systems & trust boundaries

- **EventKit**: read-only access to calendars kept on the iPad itself; data stays
  on the iPad.
- **WeatherKit**: Apple's weather service, authenticated by the app's
  entitlement (and the WeatherKit App Service on the App ID); results cached on
  the iPad. Location: a city typed in Settings, or Home Assistant's home
  location; never the iPad's own location.
- **Weather source**: Automatic (Home Assistant's `weather.*` entity when signed
  in, else Apple Weather), Apple Weather, or Home Assistant; set in Settings.
- **MeteoAlarm**: Serbia's public feed of official weather warnings (ADR 0010),
  read without a key, every 20 minutes, only when an area is chosen in Settings ›
  Weather and Warnings isn't Off. The area is picked out on the iPad: the
  requests say nothing about the household. Kept on the iPad for a restart.
- **Home Assistant** (optional): OAuth sign-in, mobile_app webhook for sensors,
  calendar events over REST (to-do lists, persons, buttons and notifications
  over WebSocket), web view with external auth. Tokens live in the Keychain.
- **Person at the panel**: can touch screens; settings need the PIN. Behind it,
  Apple Weather's **Other data sources** link opens a Safari view, from which the
  web can be browsed.
