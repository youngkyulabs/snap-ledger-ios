import SwiftUI

/// Horizontally scrolling chips that keep the selected one in view.
struct ChipRow<Value: Hashable>: View {
    let values: [Value]
    let selection: Value?
    let title: (Value) -> String
    let select: (Value) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(values, id: \.self) { value in
                        chip(for: value)
                    }
                }
                .padding(.vertical, 4)
            }
            .onAppear { proxy.scrollTo(selection, anchor: .center) }
            .onChange(of: selection) { _, new in
                withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(new, anchor: .center) }
            }
        }
    }

    private func chip(for value: Value) -> some View {
        let isSelected = value == selection
        return Button {
            select(value)
        } label: {
            HStack(spacing: 4) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .transition(.scale.combined(with: .opacity))
                }
                Text(title(value))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .foregroundStyle(isSelected ? Color.white : Color.accentColor)
            .background {
                Capsule().fill(isSelected ? Color.accentColor : Color.accentColor.opacity(0.15))
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .id(Optional(value))
    }
}

/// Warning shown under the category chips when the typed category is not one of the presets.
struct OffPresetWarning: View {
    var body: some View {
        Label("목록에 없는 카테고리예요.", systemImage: "exclamationmark.triangle.fill")
            .font(.footnote)
            .foregroundStyle(.orange)
    }
}
