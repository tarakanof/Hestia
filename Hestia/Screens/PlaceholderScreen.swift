import SwiftUI

/// Stands in for a screen that a later slice builds.
struct PlaceholderScreen: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.largeTitle)
            .foregroundColor(.white)
    }
}
