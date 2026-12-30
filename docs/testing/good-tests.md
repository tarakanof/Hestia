# Good tests

Tests that failed on a real bug between 8 and 30 December 2026, in CI or in a
local run, after which the app's code was fixed. They carry the tag `.good`.
Keep them when trimming the suite. Tag another when it catches something.

A test written red before its feature, or failing on a wrong expectation,
doesn't count.

| Test | What it caught |
| --- | --- |
| `AppLanguageTests/aChosenLanguageKeepsTheIPadsRegion` | Locale region was dropped by AppLanguage; the agent added components.region = base.region to product code, and the test then passed. |
| `CalendarHeaderTests/oneMonthWeek` | The en_US week title expectation failed; the agent then changed product code so Week and 3-day titles order by locale (Russian was wrong), a real bug, and kept the test. |
| `CalendarModelTests/forgetsEventsWhenAccessIsTakenAway` | Events stayed in the model after calendar access was revoked; the agent added an else branch in CalendarModel that clears events and bumps the generation. |
| `DayLineTests/aDragRedrawsNeitherTheGraphNorASkyItHasSeen` | rested.count <= 10 failed; the agent then changed HeaderScenery so skies differing only by the Moon share a picture, a product change that bounds the cache. |
| `DayLineTests/allOfPapersPicturesAreSmall` | The new fog layer was drawn at 2x and pushed Paper's pictures over the 32 MB budget; the agent changed fog to 1x in product code. |
| `DayLineTests/theReadingStandsOutFromAThemesSky` | Ink contrast over the sky shades fell below 4.5:1; the agent changed the product's opacity and alpha values in DayLine.swift to meet it. |
| `DayLineTests/whatFallsIsSaidOnlyWithAFigure` | On CI the Russian inch abbreviation overlapped the first rain figure, which the agent called a real layout bug to fix; the test also wrongly assumed metric units. |
| `DialHomeSkyTests/theWordsStandOutFromTheSky` | The implemented Dial Home text was below the 4.5 contrast ratio, so the agent retuned the product palette; a later edit also removed one assertion, but the first failure exposed a real contrast defect. |
| `DisplayWiringTests/oneTapOnAMemberOpensTheirPageUntilActiveEnds` | A shadowed name in DisplayStateMachine meant personPresent was not cleared on unlock; the agent fixed the product code with self.personPresent. |
| `DisplayWiringTests/reportsEachStateChangeWithItsCause` | Changes list mismatch; the agent found a shadowed name in DisplayStateMachine (assignment hit a local instead of the property) and fixed the product code. |
| `HAAuthTests/failsClosedOnAnythingElse` | The agent's own case `400, 403 where ...` only applied the where clause to 403, so a plain 400 was wrongly treated as rejected; the test caught it and the code was fixed. |
| `HeaderSceneryTests/screensaverWeatherStartsAndStops` | The new tests reproduced a real pause in Frame, Paper and Dial caused by the screensaver overriding motion; the agent removed the override so Home's motion settings apply. |
| `HeaderSceneryTests/theTextStandsOutFromTheScene` | Warm/cold and text ink contrast fell below thresholds on the new Belgrade header; the agent retuned product colours and reduced the scenery to one row, so the implementation was really failing. |
| `HomeAssistantModelTests/signingInRegistersThePanelAndItsSensors` | A later webhook-count failure matched a real throttle bug: the first send after sign-in was suppressed, and the product code was fixed in HAPanelDevice. |
| `HomeChoresTests/switchingPeopleDropsTheEarlierList` | Without .id(member.id), switching people kept the previous list and showed a false 'All done!'; the agent added the id in product code. |
| `HomeDayTests/nobodyTouchingReturnsToEveryoneAndToday` | A shadowed name meant self.personPresent was never set in DisplayStateMachine, so the state stayed wrong; the agent fixed the product code. |
| `HomeScaleTests/aPageNarrowedMidGlideEndsTheMovement` | The test reproduced a real bug where a narrowed page kept the scale in motion; the agent fixed HomeScale.swift and the test passed. |
| `HomeScaleTests/everyPlanInSightIsDrawn` | Without the clip the plan strip painted over others, so the test went red; the agent then added the clip to HomeScale, a real product bug. |
| `HomeScaleTests/noPictureOfTheScaleIsWiderThanATexture` | The size test exposed that pictures wider than a Metal texture were not drawn in the real app; the agent confirmed the cause and changed the product tiling. |
| `HomeScaleTests/theClockDoesNotMoveABrowsedScale` | A fast drag left the day stale, so the clock moved a browsed scale; the agent fixed HomeScale to track the day the page was last given. |
| `LanguageTests/homeChangesLanguageWithoutARestart` | Besides test-expectation fixes (title case, date abbreviation, and a US-region CI failure), a failure in the same block exposed a real layout defect where Grandma and Grandpa were both cut to Gra, and the product layout was fixed. |
| `LivingSkyTests/aNewReportsMoonIsDrawnWhileTheScreenIsOpen` | The new test exposed a real crash where the graph's drawing wrote to its list from two places at once; the agent fixed LivingSky.swift. |
| `LivingSkyTests/closingStopsThePlayAndFreesThePictures` | The tests exposed a real crash: the graph's drawing wrote to its list from two places at once; the agent fixed LivingSky.swift. |
| `LivingSkyTests/nothingInTheGraphLiesOverAnother` | The overlap check found the wind sock standing over the tower when weather text is long, a real layout bug, and the agent changed the product layout to fix it. |
| `LivingSkyTests/theHandlesHeightHasNoJumpAndNoKink` | The handle height jumped or bent in some summer and winter cases, and the agent fixed the product twilight curve in LivingSky.swift. |
| `PanelSettingsModelTests/changedTimeoutsApplyWithoutARestart` | A shadowed name in DisplayStateMachine and a removeDuplicates in the panel feed suppressed repeated presence results, a real bug the test exposed, and the product code was fixed. |
| `PanelSettingsModelTests/nightHoursChangedInSettingsDoNotCloseIt` | The test exposed a shadowed name in DisplayStateMachine that broke the night state, which the agent fixed in product code. |
| `PaperHomeSceneTests/thePaperIsClearBehindTheWords` | Trimming the Paper wash uncovered the last line of words and the contrast test caught it; the agent restored the wash padding in product code. |
| `ReadingContextTests/aPickedDayKeepsItsPlaceInTheMonth` | Paging by month from the 31st lost the day (Feb 28 then back to Mar 28), a real bug in ReadingContext; the agent added monthDay tracking to the product code. |
| `SchoolHomeTests/theNextSchoolDayStopsShortOfTheMenuButton` | A line of lessons could run under the Paper theme's menu button; the new test failed on the old code, the agent moved the clearance to the theme inset, and Codex found the same problem. |
| `SeasonTests/smokeStaysClearOfTheWaterfront` | The smoke overlapped the waterfront (14 issues) on the old layout; the agent moved the towers and the test then passed and the smoke stayed clear. |
| `SeasonTests/theTowerStandsBetweenTheClockAndTheWeather` | On a larger iPad the header and tower scaled while the clock did not, so the wind sock met the tower; the agent fixed the layout to follow the header's height and shrank the clock font. |
| `SeasonTests/treesAndChimneysStandClearOfTheWaterfront` | Trees and chimneys were landing in the waterfront, a real layout bug, and the agent changed the product sprite and layout positions to clear it. |
| `SettingsScreenTests/settingsFitTheRoomAboveTheKeyboard` | sizeThatFits exceeded the room; reviewers were right that the column needed 386 pt, and the agent fixed the settings layout so it shrinks. |
| `SkySignTests/aTapSaysWhatIsKnown` | In the US region on CI the rain figure overlapped the Russian inch unit, so labels were missing; the agent reserved room for the unit in the graph layout in LivingSky and tested both regions. |
| `SkySignTests/everyFrameIsWhole` | The new edge test showed that in a calm the hanging windsock was cut off by its box, a real fault; the agent resized the windsock to fit. |
| `SkySignTests/theMoonIsDrawnInItsPlace` | Skies differing only by the small Moon shared a cached big picture, so the Moon was missing; the agent fixed the cache key in HeaderScenery.swift (the threshold was also loosened, but the product bug was real). |
| `ThemedHomeTests/homeShowsAButtonForEveryMember` | The 60 pt minimum touch target failed because the crowded rows were 48 pt; the agent restored 60 pt in product code (FamilyHome.swift), so the implementation was really wrong. |
| `WeatherTimelineTests/theSkyFollowsTheHourAndTheDaysSummary` | A day with no hours made the sky use an instant that gave the wrong fall and light; the agent fixed WeatherTimeline to use noon when hours are empty. |
