import Foundation
import HestiaKit
import SwiftUI
import Testing
@testable import Hestia

/// The note's words in both languages. The language is global, so these tests
/// never suspend while it isn't System (see `LanguageTests`).
@MainActor
@Suite(.serialized)
struct WeatherNoteTextTests {
    private static let now = Date(timeIntervalSince1970: 1_796_828_400)  // 2026-12-09 15:00 UTC
    private static func at(_ hours: Int) -> Date { now.addingTimeInterval(Double(hours) * 3600) }

    /// The rest dry, calm and cool.
    private static func note(
        _ hours: [Int: WeatherCondition] = [:], temperature: Double = 6, warmer: Double = 0, gusts: Set<Int> = [], count: Int = 13
    ) -> WeatherNote {
        func wind(_ hour: Int) -> WeatherWind? { WeatherWind(speed: 4, gust: gusts.contains(hour) ? 17 : 7) }
        return WeatherNote(
            WeatherReport(
                now: WeatherNow(temperature: temperature, condition: hours[0] ?? .cloudy, wind: wind(0)),
                hours: (0..<count).map { hour in
                    HourForecast(
                        date: at(hour), temperature: temperature + (hour >= 4 ? warmer : 0),
                        condition: hours[hour] ?? .cloudy, wind: wind(hour)
                    )
                },
                days: [], provider: .sample, fetchedAt: now
            ),
            now: now
        )
    }

    private func lines(_ note: WeatherNote, _ language: AppLanguage) -> [String] {
        defer { AppText.use(.system) }
        AppText.use(language)
        return note.lines
    }

    /// The iPad's region sets the clock ("18:00" or "06:00 PM").
    private func time(_ hours: Int, _ language: AppLanguage) -> String {
        defer { AppText.use(.system) }
        AppText.use(language)
        return hourText(Self.at(hours))
    }

    @Test func aDryDay() {
        #expect(lines(Self.note(), .english) == ["Coat.", "No rain ahead."])
        #expect(lines(Self.note(), .russian) == ["Пальто.", "Без дождя."])
        #expect(lines(Self.note(temperature: 22), .english) == ["No jacket needed.", "No rain ahead."])
        #expect(lines(Self.note(temperature: 22), .russian) == ["Куртка не нужна.", "Без дождя."])
    }

    @Test func rainLater() {
        let note = Self.note([3: .rain, 4: .rain])
        #expect(lines(note, .english) == ["Coat, umbrella.", "Rain from \(time(3, .english))."])
        #expect(lines(note, .russian) == ["Пальто, зонт.", "Дождь с \(time(3, .russian))."])
    }

    @Test func aWindyWetDayHasNoUmbrella() {
        let note = Self.note([0: .rain, 1: .rain, 2: .rain], gusts: [0, 1, 2, 3])
        #expect(lines(note, .english) == [
            "Coat, hood.", "Rain until \(time(3, .english)).", "Windy until \(time(4, .english)).",
        ])
        #expect(lines(note, .russian) == [
            "Пальто, капюшон.", "Дождь до \(time(3, .russian)).", "Ветрено до \(time(4, .russian)).",
        ])

        let mild = Self.note([2: .rain], temperature: 15, gusts: [2])
        #expect(lines(mild, .english).first == "Raincoat.")
        #expect(lines(mild, .russian).first == "Дождевик.")
    }

    @Test func rainTurningToSnow() {
        let later = Self.note([2: .rain, 3: .rain, 4: .snow], temperature: 0)
        #expect(lines(later, .english) == [
            "Warm coat, umbrella, boots.", "Rain from \(time(2, .english)), snow from \(time(4, .english)).",
        ])
        #expect(lines(later, .russian) == [
            "Тёплое пальто, зонт, ботинки.", "Дождь с \(time(2, .russian)), снег с \(time(4, .russian)).",
        ])

        let apart = Self.note([0: .rain, 3: .snow], temperature: 1)
        #expect(lines(apart, .english)[1] == "Rain until \(time(1, .english)). Snow from \(time(3, .english)).")
        #expect(lines(apart, .russian)[1] == "Дождь до \(time(1, .russian)). Снег с \(time(3, .russian)).")

        let already = Self.note([0: .rain, 1: .rain, 2: .snow], temperature: 1)
        #expect(lines(already, .english)[1] == "Rain now, snow from \(time(2, .english)).")
        #expect(lines(already, .russian)[1] == "Сейчас дождь, с \(time(2, .russian)) снег.")
    }

    @Test func aWarmerAfternoon() {
        let note = Self.note(warmer: 8)
        #expect(lines(note, .english).last == "Warmer from \(time(4, .english)).")
        #expect(lines(note, .russian).last == "С \(time(4, .russian)) теплее.")
    }

    @Test func whatTheForecastDoesNotSay() {
        #expect(lines(Self.note(count: 4), .english) == ["Coat.", "No rain before \(time(4, .english))."])
        #expect(lines(Self.note(count: 4), .russian) == ["Пальто.", "Без дождя до \(time(4, .russian))."])
        #expect(lines(Self.note(count: 0), .english) == ["Coat.", "Rain forecast unavailable."])
        #expect(lines(Self.note(count: 0), .russian) == ["Пальто.", "Прогноз осадков недоступен."])
    }

    /// Every sentence the note can make, so none falls back to English.
    @Test func everySentenceHasRussian() {
        let date = Self.at(3)
        let timings: [WeatherNote.Timing] = [.now, .until(date), .continues, .from(date), .around(date)]
        var skies: [WeatherNote.Sky] = [.dry, .dryUntil(date), .unavailable, .outdated]
        for (kind, other) in [(Precipitation.rain, Precipitation.snow), (.snow, .rain)] {
            skies += timings.map { .falls(kind, $0) }
            skies += [.turns(kind, from: nil, to: other, date), .turns(kind, from: date, to: other, date)]
        }
        var note = Self.note()
        func check() {
            let russian = lines(note, .russian).joined(separator: " ")
            #expect(russian.range(of: "[A-Za-z]{3,}", options: .regularExpression) == nil, "\(russian)")
            #expect(!russian.contains("%"), "\(russian)")
        }
        for sky in skies { note.sky = sky; check() }
        for timing in timings { note.wind = timing; check() }
        note.wind = nil
        for swing in [WeatherNote.Swing.warmer(date), .colder(date)] { note.swing = swing; check() }
        note.boots = true
        for wear in [WeatherNote.Wear.warmCoat, .coat, .jacket, .noJacket, nil] {
            for gear in [WeatherNote.RainGear.umbrella, .hood, .either, nil] {
                note.wear = wear
                note.rainGear = gear
                check()
            }
        }
    }
}
