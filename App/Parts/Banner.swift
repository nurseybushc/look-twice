import SwiftUI

/// Something the user should know on this screen, and what they can do about it.
struct Banner<Buttons: View>: View {
    let title: LocalizedStringResource
    var line: LocalizedStringResource?
    let symbol: String
    var tint = Color.accentColor
    @ViewBuilder let buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    if let line { Text(line).font(.subheadline) }
                }
            }
            .accessibilityElement(children: .combine)
            FlowLayout(spacing: 8) { buttons }.buttonStyle(.roomy)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Banner where Buttons == EmptyView {
    init(title: LocalizedStringResource, line: LocalizedStringResource? = nil, symbol: String, tint: Color = .accentColor) {
        self.init(title: title, line: line, symbol: symbol, tint: tint) { EmptyView() }
    }
}
