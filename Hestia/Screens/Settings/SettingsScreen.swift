import HestiaKit
import SwiftUI

// Settings (ADR 0009): the areas on the left, one area's page on the right,
// and at most one page over it (a member's also opens their timetable). A new setting is a row on an area's page; an
// item with fields of its own is a `SettingsRoute` of its own.

/// The areas, in the order of the list. Each has one page.
enum SettingsArea: String, CaseIterable, Identifiable {
    case family, calendar, screen, weather, homeAssistant, general

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .family: "Family"
        case .calendar: "Calendar"
        case .screen: "Screen"
        case .weather: "Weather"
        case .homeAssistant: "Home Assistant"
        case .general: "General"
        }
    }

    var symbol: String {
        switch self {
        case .family: "person.2"
        case .calendar: "calendar"
        case .screen: "sun.max"
        case .weather: "cloud.sun"
        case .homeAssistant: "house"
        case .general: "gearshape"
        }
    }
}

/// The pages that open over an area's page. None of them opens another, except
/// a member's, which opens their timetable (ADR 0009).
enum SettingsRoute: Hashable {
    /// Nil for a new one.
    case member(UUID?)
    case timetable(UUID)
    case countdown(UUID?)
    case buttons
    case pin

    /// Holds a draft until Save, so the list of areas and Done wait for it.
    var isEditor: Bool {
        switch self {
        case .member, .timetable, .countdown: true
        case .buttons, .pin: false
        }
    }

    /// For the log: the kind of page, never whose.
    var logName: String {
        switch self {
        case .member: "member"
        case .timetable: "timetable"
        case .countdown: "countdown"
        case .buttons: "buttons"
        case .pin: "pin"
        }
    }
}

/// What the pages work with, made once each time Settings opens. Each page
/// observes only the models it shows; the shell observes none, so a change
/// redraws one page and nothing around it.
@MainActor
final class SettingsContext {
    let lock: SettingsLock
    let language: LanguageModel
    let panel: PanelSettingsModel
    let presence: PresenceModel
    let homeAssistant: HomeAssistantModel
    let buttons: HAButtonsModel
    let dashboard: HADashboardModel
    let toDo: ToDoModel
    let people: PeopleModel
    let weather: WeatherModel
    let calendarSources: CalendarSources
    /// A calendar's colour changed: read them again so the screens show it.
    let reloadCalendar: () -> Void
    /// Typing counts as using Settings: the keyboard's taps never reach Hestia.
    let onActivity: () -> Void
    let close: () -> Void
    /// Kept here because a new language builds the shell again.
    var area = SettingsArea.family
    /// The first page has come (`SettingsBrowser.showsPage`); here for the same
    /// reason.
    var hasShownPage = false

    init(
        lock: SettingsLock, language: LanguageModel, panel: PanelSettingsModel, presence: PresenceModel,
        homeAssistant: HomeAssistantModel, buttons: HAButtonsModel, dashboard: HADashboardModel,
        toDo: ToDoModel, people: PeopleModel, weather: WeatherModel, calendarSources: CalendarSources,
        reloadCalendar: @escaping () -> Void = {}, onActivity: @escaping () -> Void = {},
        close: @escaping () -> Void = {}
    ) {
        self.lock = lock
        self.language = language
        self.panel = panel
        self.presence = presence
        self.homeAssistant = homeAssistant
        self.buttons = buttons
        self.dashboard = dashboard
        self.toDo = toDo
        self.people = people
        self.weather = weather
        self.calendarSources = calendarSources
        self.reloadCalendar = reloadCalendar
        self.onActivity = onActivity
        self.close = close
    }
}

/// Settings behind its PIN, over the whole panel and the same in every theme.
struct SettingsScreen: View {
    let context: SettingsContext
    @ObservedObject private var lock: SettingsLock

    init(context: SettingsContext) {
        self.context = context
        lock = context.lock
    }

    var body: some View {
        Group {
            if lock.stage == .unlocked {
                SettingsBrowser(context: context)
            } else {
                PinEntry(lock: lock, close: context.close)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        // One place for every text field, so a page need not remember it.
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidChangeNotification)) { _ in
            context.onActivity()
        }
        // Whether the on-screen keyboard came up: the wall iPad can't be
        // watched from the Mac, only read through its log.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
            Log.app.notice("keyboard shown")
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
            Log.app.notice("keyboard hidden")
        }
    }
}

/// The two columns. Not a `NavigationSplitView`: on iPadOS 16 its sidebar
/// button can't be removed, and it is slower to build (ADR 0009).
struct SettingsBrowser: View {
    let context: SettingsContext
    @State private var area: SettingsArea
    @State private var path: [SettingsRoute]
    /// The page comes a frame after the areas, so unlocking isn't one long
    /// frame (`SettingsForm`).
    @State private var showsPage: Bool

    init(context: SettingsContext, path: [SettingsRoute] = []) {
        self.context = context
        _area = State(initialValue: context.area)
        _path = State(initialValue: path)
        _showsPage = State(initialValue: context.hasShownPage)
    }

    private var isEditing: Bool { path.contains(where: \.isEditor) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack {
                    Text("Settings").font(.title2.bold())
                    Spacer()
                    Button("Done", action: context.close).font(.headline)
                }
                .padding(.horizontal, 20)
                .frame(height: 50)
                areas
            }
            .frame(width: 290)
            // Its rows are taller than the room above the keyboard. They go
            // under it instead of pushing Cancel and Save off the top.
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .disabled(isEditing)
            .opacity(isEditing ? 0.4 : 1)
            Divider().ignoresSafeArea()
            if showsPage {
                NavigationStack(path: $path) {
                    page
                        .navigationTitle(Text(area.title))
                        .navigationBarTitleDisplayMode(.inline)
                        .navigationDestination(for: SettingsRoute.self, destination: destination)
                }
            } else {
                Color.clear
            }
        }
        .task {
            if showsPage { return }
            await SettingsStep.next()
            (showsPage, context.hasShownPage) = (true, true)
        }
        // Beside a stall in the log: which page it was.
        .onAppear { Log.app.notice("settings area \(area.rawValue, privacy: .public)") }
        .onChange(of: area) { area in
            Log.app.notice("settings area \(area.rawValue, privacy: .public)")
        }
        .onChange(of: path) { path in
            Log.app.notice("settings page \(path.last?.logName ?? "area", privacy: .public)")
        }
    }

    /// Buttons, not a `List`: a handful of rows that never scroll.
    private var areas: some View {
        VStack(spacing: 4) {
            ForEach(SettingsArea.allCases) { item in
                Button {
                    path = []
                    area = item
                    context.area = item
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: item.symbol).frame(width: 30)
                        Text(item.title)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 48)
                    .foregroundColor(item == area ? .white : .primary)
                    .background(item == area ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
    }

    /// Only the chosen area's page exists.
    @ViewBuilder private var page: some View {
        switch area {
        case .family: FamilySettingsPage(context: context)
        case .calendar: CalendarSettingsPage(context: context)
        case .screen: ScreenSettingsPage(context: context)
        case .weather: WeatherSettingsPage(context: context)
        case .homeAssistant: HomeAssistantSettingsPage(context: context)
        case .general: GeneralSettingsPage(context: context)
        }
    }

    private func destination(_ route: SettingsRoute) -> some View {
        opened(route).navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func opened(_ route: SettingsRoute) -> some View {
        switch route {
        case .member(let id): MemberEditor(context: context, id: id)
        case .timetable(let id): SchoolTimetableEditor(panel: context.panel, member: id)
        case .countdown(let id): CountdownEditor(panel: context.panel, id: id)
        case .buttons: HAButtonPicker(buttons: context.buttons)
        case .pin: PinChangePage(change: context.lock.makePinChange())
        }
    }
}
