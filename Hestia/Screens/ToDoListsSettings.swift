import HestiaKit
import SwiftUI

/// Settings › Home Assistant › To-do Lists: HA's lists, each opening a live
/// view where items can be ticked. Family members' pages show their own list
/// outside Settings.
struct ToDoListsSettings: View {
    @ObservedObject var toDo: ToDoModel
    var onActivity: () -> Void = {}

    var body: some View {
        List {
            switch toDo.catalog {
            case .idle, .loading:
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Asking Home Assistant…").foregroundColor(.secondary)
                }
            case .failed:
                Text("Couldn't get the list from Home Assistant.").foregroundColor(.red)
                Button("Try Again") { Task { await toDo.loadCatalog() } }
            case .loaded(let lists):
                if lists.isEmpty {
                    Text("Home Assistant has no to-do lists.").foregroundColor(.secondary)
                }
                ForEach(lists) { list in
                    NavigationLink(list.name) {
                        ToDoListView(toDo: toDo, list: list, onActivity: onActivity)
                    }
                }
            }
        }
        .navigationTitle("To-do Lists")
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
        List {
            Section {
                ForEach(toDo.items(in: list.entityID)) { item in
                    Button {
                        onActivity()
                        Task { await toDo.toggle(item.uid, in: list.entityID) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(item.isDone ? .accentColor : .secondary)
                                .font(.title2)
                            Text(item.summary)
                                .strikethrough(item.isDone)
                                .foregroundColor(item.isDone ? .secondary : .primary)
                            Spacer()
                            if toDo.isPending(item.uid, in: list.entityID) { ProgressView() }
                        }
                    }
                    .disabled(toDo.connection(of: list.entityID) != .live)
                }
            } footer: {
                status
            }
        }
        .navigationTitle(list.name)
        .task(id: list.entityID) { await toDo.follow(list.entityID) }
    }

    @ViewBuilder private var status: some View {
        switch toDo.problem(in: list.entityID) {
        case .refused?: Text("Home Assistant didn't accept the tick.").foregroundColor(.red)
        case .unreachable?: Text("The tick didn't reach Home Assistant.").foregroundColor(.red)
        case nil:
            switch toDo.connection(of: list.entityID) {
            case .connecting: Text("Connecting to Home Assistant…")
            case .live: if toDo.items(in: list.entityID).isEmpty { Text("Nothing on this list.") }
            case .offline: Text("Home Assistant can't be reached. Trying again…")
            case .missing: Text("Home Assistant has no such list, or the panel may not read it.")
            case .refused, .signedOut: Text("Sign in to Home Assistant again.")
            }
        }
    }
}
