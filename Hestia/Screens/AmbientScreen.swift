import HestiaKit
import SwiftUI

/// The clock updates each minute. The sky inherits Home's motion controls.
struct AmbientScreen: View {
    let theme: Theme
    let now: Date
    let events: [CalendarEvent]
    let calendar: Calendar
    let report: WeatherReport?
    let age: WeatherRefresh.Age?

    private var look: PageLook { PageLook(theme) }

    var body: some View {
        let scene = HeaderScene(report, now: now)
        GeometryReader { geometry in
            if theme == .dial {
                DialAmbient(
                    now: now, today: Agenda.days(events, now: now, count: 1, calendar: calendar).first,
                    calendar: calendar, report: report, age: age
                )
                .padding(.bottom, geometry.size.height * 0.16)
            } else {
                page(scene: scene, height: geometry.size.height)
                    .foregroundColor(scene.ink(in: theme).text)
            }
            if let holiday = Holiday.at(now, timeZone: calendar.timeZone, events: events) {
                // Between the digits and the next event, or below Dial's ring.
                let height = geometry.size.height
                HolidayPicture(holiday: holiday, theme: theme)
                    .frame(width: min(240, height * 0.22))
                    .position(x: geometry.size.width / 2, y: height * (theme == .dial ? 0.90 : 0.735))
            }
        }
        .background {
            GeometryReader { geometry in
                belgrade(scene: scene, size: geometry.size)
            }
            .ignoresSafeArea()
        }
        .foregroundColor(look.ink)
        .background(look.page.ignoresSafeArea())
        .environment(\.pageLook, look)
    }

    /// Use the weather screen's full-height sky and independently scaled
    /// waterfront. Dial shares Frame's city under a dark sky.
    private func belgrade(scene: HeaderScene, size: CGSize) -> some View {
        let stage = LivingStage(
            theme: theme == .paper ? .paper : .frame, size: size,
            ground: size.height * (theme == .dial ? 0.94 : 0.78),
            words: size.height * 0.59, edge: size.width
        )
        return HeaderScenery(
            scene: scene, height: size.height, theme: stage.theme, stage: stage, name: "screensaver",
            behindCity: AnyView(skyDisc(scene, stage: stage))
        )
        .overlay {
            if theme == .dial {
                LinearGradient(
                    stops: [
                        .init(color: look.page.opacity(0.88), location: 0),
                        .init(color: look.page.opacity(0.78), location: 0.65),
                        .init(color: look.page.opacity(0.32), location: 0.94),
                        .init(color: look.page.opacity(0.7), location: 1)
                    ], startPoint: .top, endPoint: .bottom
                )
            } else if theme == .frame {
                LinearGradient(
                    stops: [
                        .init(color: Frame.ink.opacity(0), location: 0.77),
                        .init(color: Frame.ink.opacity(0.86), location: 0.87),
                        .init(color: Frame.ink, location: 1)
                    ], startPoint: .top, endPoint: .bottom
                )
            }
        }
        .allowsHitTesting(false)
    }

    /// Living sky normally puts its draggable handle here. On the locked
    /// panel the disc follows the horizon without controls.
    @ViewBuilder private func skyDisc(_ scene: HeaderScene, stage: LivingStage) -> some View {
        if let sun = scene.sun {
            let progress = sun.progress ?? 0.5
            Circle()
                .fill(theme == .paper ? Paper.paper : HeaderColor(0xFFDF88).color)
                .overlay(Circle().stroke(theme == .paper ? Paper.mute : .clear, lineWidth: 1.5))
                .frame(width: 54, height: 54)
                .opacity(0.35 + 0.65 * sun.strength)
                .position(
                    x: stage.size.width * (0.1 + 0.8 * progress),
                    y: stage.ground - LivingLayout.horizon - LivingLayout.climb * sin(progress * .pi)
                )
        } else if let moon = scene.moon {
            MoonDisc(phase: moon.phase, size: 48)
                .opacity(0.35 + 0.65 * moon.strength)
                .position(
                    x: stage.size.width * (0.1 + 0.8 * moon.across),
                    y: stage.ground - LivingLayout.horizon - LivingLayout.climb * moon.height
                )
        }
    }

    private func page(scene: HeaderScene, height: CGFloat) -> some View {
        let next = Agenda.next(events, now: now)
        let time = ClockText.time(now, locale: .app, timeZone: calendar.timeZone)
        return VStack(spacing: 0) {
            HStack(spacing: 30) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(now.formatted(.appDateTime.weekday(.wide)).uppercased())
                        .font(look.caps(19)).tracking(2)
                    Text(now.formatted(.appDateTime.day().month(.wide)))
                        .font(look.serif(41))
                }
                Spacer(minLength: 0)
                if let report {
                    AmbientWeather(report: report, now: now, age: age, ink: scene.ink(in: theme).text)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.65)
            .padding(.horizontal, 48)
            .frame(height: height * 0.19)
            Group {
                if theme == .frame {
                    FrameClock(time: time, size: height * 0.43)
                } else {
                    Text(time).rollingDigits(time).font(Paper.serif(height * 0.43)).tracking(-8)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.35)
            .frame(height: height * 0.45)
            .padding(.horizontal, 40)

            Spacer(minLength: 0)
            if next != nil || theme == .frame && report != nil {
                HStack(spacing: 30) {
                    if theme == .frame, let report {
                        WeatherNoteView(note: WeatherNote(report, now: now), size: 32)
                    }
                    if theme == .frame { Spacer(minLength: 0) }
                    if let next {
                        let when = Agenda.when(next, now: now, calendar: calendar)
                        if theme == .frame {
                            UpNext(event: next, when: when)
                        } else {
                            Text(AmbientWhen.text(when, calendar: next.calendarTitle))
                                .font(Paper.text(22)).foregroundColor(Paper.mute)
                            Rectangle().fill(next.color.color).frame(width: 3, height: 46)
                            Text(next.title).font(Paper.serif(42, weight: .regular))
                            Spacer(minLength: 0)
                        }
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.75)
                .foregroundColor(theme == .frame ? Frame.paper : look.ink)
                .padding(.horizontal, 48)
                .frame(height: height * 0.17)
            }
        }
    }
}

/// "UP NEXT", the title in serif italic, its time and calendar.
struct UpNext: View {
    let event: CalendarEvent
    let when: AgendaWhen

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Text("UP NEXT").font(Frame.caps(14)).tracking(1).foregroundColor(Frame.paper.opacity(0.86))
            HStack(spacing: 12) {
                Circle().fill(event.color.color).frame(width: 14, height: 14)
                Text(event.title).font(Frame.serif(42).italic()).lineLimit(1)
            }
            Text(AmbientWhen.text(when, calendar: event.calendarTitle))
                .font(Frame.text(18, weight: .regular))
                .foregroundColor(Frame.paper.opacity(0.86))
        }
    }
}

private enum AmbientWhen {
    static func text(_ when: AgendaWhen, calendar title: String) -> String {
        let time = Date.FormatStyle.appDateTime.hour().minute()
        let when: String = switch when {
        case .now(let until): String(localized: "Now, until \(until.formatted(time))", bundle: .app, locale: .app)
        case .today(let at): at.formatted(time)
        case .tomorrow(let at): String(localized: "Tomorrow \(at.formatted(time))", bundle: .app, locale: .app)
        case .later(let at): at.formatted(.appDateTime.weekday().day().hour().minute())
        }
        return [when, title].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

#Preview("Ambient") {
    ThemedAmbient(
        theme: .frame, calendar: CalendarModel(source: SampleCalendar(), requestAccess: { true }),
        weather: .preview
    )
}
