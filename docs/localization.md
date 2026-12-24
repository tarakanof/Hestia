# Localization: English and Russian

Hestia's own text is in English (the source language) and Russian. The
strings live in two String Catalogs in the app target:

- `Hestia/Localizable.xcstrings`: everything Hestia shows.
- `Hestia/InfoPlist.xcstrings`: the permission prompts (`NS…UsageDescription`).
  Each entry carries the English text too (`"en"`), copied from the build
  setting or `Config/Hestia-Info.plist`; without it Xcode marks the Russian
  as needing review.

Dates and times are not in the catalogs: they come from `Date.FormatStyle`,
`ClockText` and `Duration` formatting, so never build a date out of words.

## The language chosen in Settings

Settings › General › Language (System, English, Русский) applies without a
restart (`Hestia/App/AppLanguage.swift`). Only SwiftUI's `Text` and friends
follow it by themselves, through the environment. Everything else defaults to the
process's language, so in the app target:

- `String(localized: "…", bundle: .app, locale: .app)`, on one line;
- dates: `date.formatted(.appDateTime.weekday(.wide))`, not `.dateTime`;
- numbers, durations, percents: end the style with `.locale(.app)`;
- a function that takes a `locale:` gets `.app`.

`scripts/l10n-app-language.sh` (part of `check.sh`) lists code that doesn't.
Don't keep a localized string in a `static let`: it would stay in the first
language. The iPad's region still decides the 12-/24-hour clock, units, the
first weekday and, for some pairs, the decimal sign. Not Hestia's to change:
the Home Assistant dashboard (its own profile language), the system keyboard
and iPadOS's own prompts, and names that came from elsewhere (calendar titles,
a saved city).

To draw every screen in a chosen language, whatever the test run's:
`TEST_RUNNER_HESTIA_APP_LANGUAGE=ru` with `TEST_RUNNER_HESTIA_SNAPSHOT_DIR`,
and `-only-testing` the two snapshot suites.

The tests assume **System**: if you chose a language in the app on the
simulator you test on, delete Hestia there first.

## Adding a string

1. Write the English text in code so the compiler can extract it:
   - In a SwiftUI view, a literal is enough: `Text("Night hours")`,
     `Button("Done")`, `Section { … } header: { Text("Weather") }`. A parameter
     that passes text on to a view should be `LocalizedStringKey`, not `String`.
   - Anywhere else (a model, an error message, a `String` property shown with
     `Text(someString)`), use `String(localized: "Couldn't reach the server.")`.
     `Text(someString)` with a plain `String` is shown as is, untranslated.
   - Interpolate values, don't concatenate: `String(localized: "Sign in to \(name)")`
     gives the key `Sign in to %@`; an `Int` gives `%lld`.
   - Don't localize what isn't Hestia's text: calendar titles, names from Home
     Assistant, server addresses, log messages.
2. Add the key with its Russian translation to `Hestia/Localizable.xcstrings`.
   In Xcode: build once, open the catalog, pick **Russian**, fill in the new
   row. By hand, add an entry under `"strings"` (keys sorted):

   ```json
   "Night hours" : {
     "localizations" : {
       "ru" : {
         "stringUnit" : {
           "state" : "translated",
           "value" : "Ночные часы"
         }
       }
     }
   },
   ```

   A number that needs plural forms (Russian has one / few / many) gets
   `variations` instead of `stringUnit`: see `Too many wrong PINs. Try again
   in %lld minutes.` in the catalog.
3. Run `scripts/l10n-missing.sh`. It extracts every string from the code and
   lists those without a Russian translation; it must print nothing. It can't
   see a plain `"…"` literal used as a `String`: that is never extracted, so
   check step 1 by reading the diff.
4. Check the screen in Russian: launch with `-AppleLanguages "(ru)"` (Xcode:
   scheme › Run › Arguments), or set the simulator's language.

## Words we use

| English | Russian |
|---|---|
| Settings | Настройки |
| PIN | PIN-код |
| Ambient / Glance / Active / Night (display states) | Фоновый / Обзор / Активный / Ночной |
| Home Assistant, Hestia | not translated |
| Today / Tomorrow | Сегодня / Завтра |
| Dashboard (Home Assistant's) | Дашборд; «панель» is the iPad |

Keep Russian as short and plain as the English; the panel is read from across
the room.
