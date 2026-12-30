import SwiftUI

/// A menu as wide as its panel, showing the current choice.
struct Dropdown<Choices: View>: View {
    let label: String
    let value: String
    @ViewBuilder let choices: Choices

    init(_ label: String, value: String, @ViewBuilder choices: () -> Choices) {
        self.label = label
        self.value = value
        self.choices = choices()
    }

    var body: some View {
        Menu {
            choices.pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 8) {
                Text(label).foregroundStyle(Theme.textSecondary)
                Spacer()
                Text(value).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").foregroundStyle(Theme.textSecondary)
            }
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 10).padding(.vertical, 7)
            .box(Theme.containerHigh, border: Theme.outlineVariant.opacity(0.5), radius: 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label): \(value)")
    }
}
