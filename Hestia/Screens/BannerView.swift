import SwiftUI

/// A message from Home Assistant along the top of the panel, in Frame's style:
/// a card with a thick ink rule, title in caps, the text in serif.
struct BannerView: View {
    let banner: PanelControl.Banner
    var dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            Rectangle().fill(Frame.alert).frame(width: 6)
            VStack(alignment: .leading, spacing: 6) {
                if let title = banner.title {
                    Text(title.uppercased())
                        .font(Frame.caps(16))
                        .tracking(1.5)
                        .foregroundColor(Frame.mute)
                }
                Text(banner.message)
                    .font(Frame.serif(30))
                    .foregroundColor(Frame.ink)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 18)
            Spacer(minLength: 0)
        }
        .padding(.trailing, 24)
        // The rule takes any height it's offered: size the card to its text.
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 820, alignment: .leading)
        .background(Frame.card)
        .overlay(Rectangle().stroke(Frame.ink, lineWidth: 3))
        .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
        .padding(.top, 28)
        .padding(.horizontal, 32)
        .contentShape(Rectangle())
        .onTapGesture(perform: dismiss)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ha-banner")
    }
}
