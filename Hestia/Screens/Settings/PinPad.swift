import HestiaKit
import SwiftUI

/// Asks for the PIN, or to choose one the first time.
struct PinEntry: View {
    @ObservedObject var lock: SettingsLock
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel", action: close).font(.headline)
                Spacer()
            }
            .padding(.horizontal, 20)
            .frame(height: 50)
            PinPad(title: title, note: lock.message ?? hint, isProblem: lock.message != nil, submit: lock.submit)
                .frame(maxHeight: .infinity)
        }
    }

    private var title: LocalizedStringKey {
        switch lock.stage {
        case .choose: "Choose a Settings PIN"
        case .confirm: "Enter the PIN again"
        case .enter, .unlocked: "Enter the Settings PIN"
        }
    }

    private var hint: String {
        switch lock.stage {
        case .choose: String(localized: "4 to 8 digits. Anyone at the panel will need it to change settings.", bundle: .app, locale: .app)
        case .enter: String(localized: "Forgot the PIN? Delete Hestia and install it again from the Mac that set up this iPad.", bundle: .app, locale: .app)
        case .confirm, .unlocked: " "
        }
    }
}

/// General › Change PIN.
struct PinChangePage: View {
    @StateObject private var change: PinChange
    @Environment(\.dismiss) private var dismiss

    init(change: @autoclosure @escaping () -> PinChange) {
        _change = StateObject(wrappedValue: change())
    }

    var body: some View {
        Group {
            if change.stage == .done {
                VStack(spacing: 20) {
                    Text("PIN changed").font(.title2.bold())
                    Button("Done") { dismiss() }.buttonStyle(.borderedProminent)
                }
            } else {
                PinPad(title: title, note: change.message ?? hint, isProblem: change.message != nil, submit: change.submit)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(Text("Change PIN"))
    }

    private var title: LocalizedStringKey {
        switch change.stage {
        case .current: "Enter the current PIN"
        case .new: "Choose a new PIN"
        case .confirm: "Enter the new PIN again"
        case .done: "PIN changed"
        }
    }

    private var hint: String {
        change.stage == .new ? String(localized: "4 to 8 digits.", bundle: .app, locale: .app) : " "
    }
}

/// The digits, as on the iPad's own lock screen. Buttons, not a text field:
/// bringing up the keyboard is slow on the wall iPad, and its digits are small.
struct PinPad: View {
    let title: LocalizedStringKey
    let note: String
    var isProblem = false
    let submit: (String) -> Void
    @State private var entry = ""

    var body: some View {
        VStack(spacing: 18) {
            Text(title).font(.title2.bold())
            HStack(spacing: 14) {
                ForEach(0..<max(entry.count, PinRules.lengths.lowerBound), id: \.self) { index in
                    Image(systemName: index < entry.count ? "circle.fill" : "circle")
                }
            }
            .font(.system(size: 16))
            .frame(height: 24)
            VStack(spacing: 12) {
                ForEach([1, 4, 7], id: \.self) { first in
                    HStack(spacing: 12) {
                        ForEach(first..<first + 3, id: \.self) { key(digit: $0) }
                    }
                }
                HStack(spacing: 12) {
                    key(label: Image(systemName: "delete.left")) { entry = String(entry.dropLast()) }
                        .disabled(entry.isEmpty)
                        .opacity(entry.isEmpty ? 0.4 : 1)
                    key(digit: 0)
                    key(label: Image(systemName: "checkmark").bold()) {
                        let pin = entry
                        entry = ""
                        submit(pin)
                    }
                    .disabled(entry.isEmpty)
                    .opacity(entry.isEmpty ? 0.4 : 1)
                }
            }
            Text(note)
                .foregroundColor(isProblem ? .red : .secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460, minHeight: 44, alignment: .top)
        }
    }

    private func key(digit: Int) -> some View {
        key(label: Text(verbatim: "\(digit)")) {
            if entry.count < PinRules.lengths.upperBound { entry += "\(digit)" }
        }
    }

    private func key(label: some View, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label
                .font(.title)
                .frame(width: 96, height: 72)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        }
        .foregroundColor(.primary)
    }
}
