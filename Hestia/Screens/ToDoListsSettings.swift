import HestiaKit
import SwiftUI

/// Settings › Home Assistant › To-do Lists: HA's lists, each opening a live
/// view where items can be ticked. Family members' pages show their own list
/// outside Settings.
struct ToDoListsSettings: View {
    @ObservedObject var toDo: ToDoModel
    var onActivity: () -> Void = {}

    var body: some View {
        SettingsPage(title: Text("To-do Lists")) {
            SettingsSection {
                switch toDo.catalog {
                case .idle, .loading:
                    SettingsWait(text: "Asking Home Assistant…")
                case .failed:
                    SettingsNote(text: Text("Couldn't get the list from Home Assistant."), isProblem: true)
                    Button("Try Again") { Task { await toDo.loadCatalog() } }
                        .buttonStyle(FrameButtonStyle(kind: .outline))
                        .settingsRow()
                case .loaded(let lists):
                    if lists.isEmpty {
                        SettingsNote(text: Text("Home Assistant has no to-do lists."))
                    }
                    ForEach(lists) { list in
                        SettingsLink {
                            ToDoListView(toDo: toDo, list: list, onActivity: onActivity)
                        } label: {
                            Text(list.name)
                        }
                    }
                }
            }
        }
        // Fresh each time, so lists added in HA since show up.
        .task { await toDo.loadCatalog() }
    }
}

/// One to-do list, live while shown; a tap ticks an item done or opens it again.
struct ToDoListView: View {
    @ObservedObject var toDo: ToDoModel
    let list: HAToDoList
    var onActivity: () -> Void = {}

    var body: some View {
        SettingsPage(title: Text(list.name)) {
            VStack(alignment: .leading, spacing: 10) {
                if !toDo.items(in: list.entityID).isEmpty {
                    SettingsSection(lazy: true) {
                        ForEach(toDo.items(in: list.entityID)) { item in
                            row(item)
                        }
                    }
                }
                status
            }
        }
        // Again after a new sign-in: the old follow ends with it.
        .task(id: "\(list.entityID) \(toDo.generation)") { await toDo.follow(list.entityID) }
    }

    private func row(_ item: HAToDoItem) -> some View {
        Button {
            onActivity()
            Task { await toDo.toggle(item.uid, in: list.entityID) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: item.isDone ? "checkmark.square.fill" : "square")
                    .font(.system(size: 24, weight: .semibold))
                Text(item.summary)
                    .strikethrough(item.isDone)
                    .multilineTextAlignment(.leading)
                Spacer()
                if toDo.isPending(item.uid, in: list.entityID) { ProgressView() }
            }
            .foregroundColor(item.isDone ? Frame.ink.opacity(0.5) : Frame.ink)
            .settingsRow()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(toDo.connection(of: list.entityID) != .live)
    }

    @ViewBuilder private var status: some View {
        if let message = toDo.statusMessage(in: list.entityID) {
            Text(message)
                .font(Frame.serif(17))
                .foregroundColor(toDo.problem(in: list.entityID) == nil ? Frame.ink.opacity(0.65) : Frame.alert)
        }
    }
}
