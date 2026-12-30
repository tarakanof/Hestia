# Good tests

Tests that failed on a real bug between 8 and 30 December 2026, in CI or in a
local run, after which the app's code was fixed. They carry the tag `.good`.
Keep them when trimming the suite. Tag another when it catches something.

A test written red before its feature, or failing on a wrong expectation,
doesn't count.

| Test | What it caught |
| --- | --- |
| `AppLanguageTests/aChosenLanguageKeepsTheIPadsRegion` | Choosing a language in Settings dropped the iPad's region. |
| `CalendarHeaderTests/oneMonthWeek` | Week and 3-day titles had the wrong order in Russian. |
| `CalendarModelTests/forgetsEventsWhenAccessIsTakenAway` | Events stayed on screen after calendar access was revoked. |
| `DayLineTests/aDragRedrawsNeitherTheGraphNorASkyItHasSeen` | Skies differing only by the Moon were each drawn and kept, so the cache grew. |
| `DayLineTests/allOfPapersPicturesAreSmall` | Paper's fog was drawn at 2x and went over the 32 MB picture budget. |
| `DayLineTests/theReadingStandsOutFromAThemesSky` | Text over the sky fell below 4.5:1 contrast. |
| `DayLineTests/whatFallsIsSaidOnlyWithAFigure` | The Russian inch unit lay over the first rain figure (US region). |
| `DialHomeSkyTests/theWordsStandOutFromTheSky` | Dial's Home text was below 4.5:1 contrast. |
| `DisplayWiringTests/oneTapOnAMemberOpensTheirPageUntilActiveEnds` | A shadowed name in `DisplayStateMachine` left the presence state unset. |
| `DisplayWiringTests/reportsEachStateChangeWithItsCause` | The same shadowed name: state changes were reported wrongly. |
| `HAAuthTests/failsClosedOnAnythingElse` | A plain 400 from Home Assistant was taken for a refused token. |
| `HeaderSceneryTests/screensaverWeatherStartsAndStops` | The screensaver's weather stood still in all three themes. |
| `HeaderSceneryTests/theTextStandsOutFromTheScene` | Text over the Belgrade header was too faint. |
| `HomeAssistantModelTests/signingInRegistersThePanelAndItsSensors` | The throttle swallowed the first sensor report after sign-in. |
| `HomeChoresTests/switchingPeopleDropsTheEarlierList` | Switching people kept the last person's chores and showed a false "All done!". |
| `HomeDayTests/nobodyTouchingReturnsToEveryoneAndToday` | The same shadowed name: Home did not go back to everyone and today. |
| `HomeScaleTests/aPageNarrowedMidGlideEndsTheMovement` | A page narrowed mid-glide left the scale moving for good. |
| `HomeScaleTests/everyPlanInSightIsDrawn` | The strip of plans painted over its neighbours. |
| `HomeScaleTests/noPictureOfTheScaleIsWiderThanATexture` | Pictures wider than a Metal texture were not drawn at all. |
| `HomeScaleTests/theClockDoesNotMoveABrowsedScale` | After a fast drag the clock moved the day being browsed. |
| `LanguageTests/homeChangesLanguageWithoutARestart` | Grandma and Grandpa were both cut to "Gra". |
| `LivingSkyTests/aNewReportsMoonIsDrawnWhileTheScreenIsOpen` | Crash: the graph's drawing wrote to one list from two places at once. |
| `LivingSkyTests/closingStopsThePlayAndFreesThePictures` | The same crash. |
| `LivingSkyTests/nothingInTheGraphLiesOverAnother` | The wind sock stood over the tower when the weather text was long. |
| `LivingSkyTests/theHandlesHeightHasNoJumpAndNoKink` | The handle's height jumped at twilight on some summer and winter days. |
| `PanelSettingsModelTests/changedTimeoutsApplyWithoutARestart` | The shadowed name, and repeated presence results that were filtered out. |
| `PanelSettingsModelTests/nightHoursChangedInSettingsDoNotCloseIt` | The shadowed name: the night state broke. |
| `PaperHomeSceneTests/thePaperIsClearBehindTheWords` | A trimmed wash left the last line of words on the drawing. |
| `ReadingContextTests/aPickedDayKeepsItsPlaceInTheMonth` | Paging by month from the 31st lost the day. |
| `SchoolHomeTests/theNextSchoolDayStopsShortOfTheMenuButton` | A line of lessons ran under Paper's menu button. |
| `SeasonTests/smokeStaysClearOfTheWaterfront` | Smoke lay over the Belgrade Waterfront. |
| `SeasonTests/theTowerStandsBetweenTheClockAndTheWeather` | On a larger iPad the tower met the wind sock. |
| `SeasonTests/treesAndChimneysStandClearOfTheWaterfront` | Trees and chimneys stood in the Waterfront. |
| `SettingsScreenTests/settingsFitTheRoomAboveTheKeyboard` | Settings did not fit above the keyboard. |
| `SkySignTests/aTapSaysWhatIsKnown` | The rain figure lay over the Russian inch unit (US region). |
| `SkySignTests/everyFrameIsWhole` | In a calm the hanging wind sock was cut off. |
| `SkySignTests/theMoonIsDrawnInItsPlace` | A cached sky was reused without its Moon. |
| `ThemedHomeTests/homeShowsAButtonForEveryMember` | Touch targets shrank to 48 pt; 60 is the minimum. |
| `WeatherTimelineTests/theSkyFollowsTheHourAndTheDaysSummary` | A day with no hours showed the wrong weather and light. |
