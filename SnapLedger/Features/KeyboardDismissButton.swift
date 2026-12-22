import SwiftUI

/// Trailing button above the keyboard that ends editing.
struct KeyboardDismissButton: View {
    let dismiss: () -> Void

    var body: some View {
        HStack {
            Spacer()
            Button(action: dismiss) {
                Image(systemName: "keyboard.chevron.compact.down")
                    .padding(4)
            }
            .buttonStyle(.glass)
            .accessibilityLabel("키보드 닫기")
        }
        .padding(.vertical, 8)
        .padding(.horizontal)
    }
}
