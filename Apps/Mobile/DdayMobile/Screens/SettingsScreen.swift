import DdayCore
import SwiftUI
import UIKit
import WidgetKit

struct SettingsScreen: View {
    @EnvironmentObject private var model: MobileAppModel
    @Environment(\.dynamicTypeSize) private var size
    private var swatchColumns: [GridItem] {
        [GridItem(.adaptive(minimum: size.isAccessibilitySize ? 130 : 64), spacing: 10)]
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(model.text.languageLabel) {
                    Picker(model.text.languageLabel, selection: $model.appLanguage) {
                        ForEach(AppLanguage.allCases, id: \.rawValue) { language in
                            Text(model.text.languageTitle(language)).tag(language)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section(model.text.data) {
                    Button {
                        Task {
                            await model.refreshConferenceData()
                        }
                    } label: {
                        HStack {
                            Text(model.text.checkConferenceListUpdates)
                            Spacer()
                            if model.isUpdatingData {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(model.isUpdatingData)

                    LabeledContent(model.text.korean ? "마지막 목록 업데이트" : "Last catalog update") {
                        if let date = model.lastCatalogUpdate {
                            Text(date, format: .dateTime.year().month().day().hour().minute())
                        } else {
                            Text(model.text.korean ? "아직 없음" : "Not yet")
                        }
                    }
                    .accessibilityIdentifier("settings.lastCatalogUpdate")

                    if let updateMessage = model.updateMessage {
                        Text(updateMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section(model.text.widgetAppearance) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(model.text.widgetAppearanceDescription)
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        VStack(alignment: .leading, spacing: 10) {
                            Text(model.text.widgetBackground)
                                .font(.subheadline)
                                .fontWeight(.semibold)

                            LazyVGrid(columns: swatchColumns, alignment: .leading, spacing: 12) {
                                ForEach(MobileWidgetBackground.allCases, id: \.rawValue) { background in
                                    WidgetColorSwatch(
                                        title: model.text.widgetBackgroundTitle(background),
                                        color: background.previewColor(
                                            customRGB: model.widgetAppearance.backgroundRGB
                                        ),
                                        foreground: background.swatchForeground(
                                            customRGB: model.widgetAppearance.backgroundRGB
                                        ),
                                        selected: model.widgetAppearance.background == background
                                    ) {
                                        model.setWidgetBackground(background)
                                    }
                                }
                            }

                            if model.widgetAppearance.background == .glass {
                                RGBColorEditor(
                                    title: model.text.widgetGlassTint,
                                    rgbLabel: model.text.rgbValues,
                                    chooseColorLabel: model.text.chooseColor,
                                    value: model.widgetAppearance.backgroundRGB,
                                    onChange: model.setWidgetGlassTint
                                )
                            }
                        }

                        WidgetAppearancePreview()

                        VStack(alignment: .leading, spacing: 10) {
                            Text(model.text.widgetTextColor)
                                .font(.subheadline)
                                .fontWeight(.semibold)

                            LazyVGrid(columns: swatchColumns, alignment: .leading, spacing: 12) {
                                ForEach(MobileWidgetTextColor.allCases, id: \.rawValue) { textColor in
                                    WidgetColorSwatch(
                                        title: model.text.widgetTextColorTitle(textColor),
                                        color: textColor.previewColor(
                                            customRGB: model.widgetAppearance.textRGB
                                        ),
                                        foreground: textColor.swatchForeground(
                                            customRGB: model.widgetAppearance.textRGB
                                        ),
                                        selected: model.widgetAppearance.textColor == textColor
                                    ) {
                                        model.setWidgetTextColor(textColor)
                                    }
                                }
                            }

                            if model.widgetAppearance.textColor == .custom {
                                RGBColorEditor(
                                    title: model.text.widgetCustomTextColor,
                                    rgbLabel: model.text.rgbValues,
                                    chooseColorLabel: model.text.chooseColor,
                                    value: model.widgetAppearance.textRGB,
                                    onChange: model.setWidgetCustomTextColor
                                )
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }

                Section(model.text.notifications) {
                    Toggle(
                        model.text.enableNotifications,
                        isOn: Binding(
                            get: { model.notificationsEnabled },
                            set: { isEnabled in
                                Task {
                                    await model.setNotificationsEnabled(isEnabled)
                                }
                            }
                        )
                    )

                    Text(model.text.notificationDescription)
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    if let notificationMessage = model.notificationMessage {
                        Text(notificationMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section(model.text.privacy) {
                    Text(model.text.privacyBody)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(model.text.settingsTab)
        }
    }
}

private struct WidgetAppearancePreview: View {
    @EnvironmentObject private var model: MobileAppModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = WidgetPalette(appearance: model.widgetAppearance, darkMode: colorScheme == .dark)
        let korean = model.text.korean
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 8) {
                let content = ExpandedWidgetSelection(
                    main: model.selectedSummary?.widgetSnapshot,
                    secondary: model.secondarySummary?.widgetSnapshot
                )
                let title = korean ? "전체 색상 미리보기" : "Full Color Preview"
                Text(content.first == nil ? (korean ? "미리보기 · 예시 일정" : "Preview · Example deadline") : title)
                    .font(.subheadline.weight(.semibold))

                Group {
                    if let main = content.first, let secondary = content.second {
                        DualDeadlineWidget(family: .systemMedium, main: main, secondary: secondary, palette: palette)
                    } else {
                        MediumDeadlineWidget(
                            snapshot: content.first ?? example(korean: korean, now: context.date),
                            palette: palette
                        )
                    }
                }
                .frame(maxWidth: 360, minHeight: 150)
                .background(palette.background, in: shape)
                .clipShape(shape)
                .overlay {
                    shape.strokeBorder(Color.secondary.opacity(0.25), lineWidth: 0.5)
                    if model.widgetAppearance.background == .glass {
                        shape.inset(by: 1).stroke(Color.white.opacity(0.58), lineWidth: 0.8)
                    }
                }
                .frame(maxWidth: .infinity)
                .privacySensitive()

                if palette.usesFallback {
                    Label(
                        korean
                            ? "선택한 색은 배경과 구분하기 어려워 위젯에 검은색 또는 흰색 글씨로 표시됩니다."
                            : "The selected color has low contrast. The widget uses black or white text for readability.",
                        systemImage: "circle.lefthalf.filled"
                    )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func example(korean: Bool, now: Date) -> MobileWidgetDeadlineSnapshot {
        let date = Calendar.current.date(byAdding: .day, value: 13, to: now) ?? now
        let format = Date.FormatStyle(locale: Locale(identifier: korean ? "ko_KR" : "en_US")).month().day()
        return MobileWidgetDeadlineSnapshot(
            title: "ACL", deadlineText: "D-13", deadlineLabel: korean ? "본문 마감" : "Full Paper Deadline",
            localDateText: date.formatted(format), sourceDateText: "", deadlineDate: date, updatedAt: now,
            hasExactTime: false
        )
    }
}

private struct RGBColorEditor: View {
    @Environment(\.dynamicTypeSize) private var size
    let title: String
    let rgbLabel: String
    let chooseColorLabel: String
    let value: MobileWidgetRGBColor
    let onChange: (MobileWidgetRGBColor) -> Void

    var body: some View {
        let stacked = size >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                             : AnyLayout(HStackLayout(spacing: 10))
        VStack(alignment: .leading, spacing: 10) {
            layout {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if !stacked { Spacer(minLength: 0) }

                Text("\(rgbLabel) · \(value.hexText)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                ColorPicker(
                    chooseColorLabel,
                    selection: Binding(
                        get: { value.color },
                        set: { onChange(MobileWidgetRGBColor(color: $0)) }
                    ),
                    supportsOpacity: false
                )
                .labelsHidden()
            }

            layout {
                RGBChannelField(title: "R", value: channelBinding(\.red))
                RGBChannelField(title: "G", value: channelBinding(\.green))
                RGBChannelField(title: "B", value: channelBinding(\.blue))
            }
        }
        .padding(12)
        .background(
            Color.secondary.opacity(0.08),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }

    private func channelBinding(
        _ keyPath: WritableKeyPath<MobileWidgetRGBColor, Int>
    ) -> Binding<Int> {
        Binding(
            get: { value[keyPath: keyPath] },
            set: { newValue in
                var updated = value
                updated[keyPath: keyPath] = min(max(newValue, 0), 255)
                onChange(updated)
            }
        )
    }
}

private struct RGBChannelField: View {
    let title: String
    @Binding var value: Int

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)

            TextField(title, value: $value, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.roundedBorder)
        }
    }
}

private struct WidgetColorSwatch: View {
    let title: String
    let color: Color
    let foreground: Color
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(color)
                        .frame(width: 54, height: 38)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(selected ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: selected ? 2 : 1)
                        )

                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(foreground)
                    }
                }

                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private extension MobileWidgetBackground {
    func previewColor(customRGB: MobileWidgetRGBColor) -> Color {
        switch self {
        case .system:
            return Color(.systemGray5)
        case .glass:
            return customRGB.color
        case .white:
            return .white
        case .black:
            return .black
        case .navy:
            return MobileWidgetRGBColor.navy.color
        }
    }

    func swatchForeground(customRGB: MobileWidgetRGBColor) -> Color {
        switch self {
        case .black, .navy:
            return .white
        case .glass:
            return customRGB.contrastingText.color
        case .system:
            return .primary
        case .white:
            return .black
        }
    }
}

private extension MobileWidgetTextColor {
    func previewColor(customRGB: MobileWidgetRGBColor) -> Color {
        switch self {
        case .automatic:
            return Color(.systemGray4)
        case .black:
            return .black
        case .white:
            return .white
        case .custom:
            return customRGB.color
        }
    }

    func swatchForeground(customRGB: MobileWidgetRGBColor) -> Color {
        switch self {
        case .black:
            return .white
        case .custom:
            return customRGB.contrastingText.color
        case .automatic:
            return .primary
        case .white:
            return .black
        }
    }
}

private extension MobileWidgetRGBColor {
    var hexText: String {
        String(format: "#%02X%02X%02X", red, green, blue)
    }

    init(color: Color) {
        let uiColor = UIColor(color)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0

        if uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
            self.init(
                red: Int((red * 255).rounded()),
                green: Int((green * 255).rounded()),
                blue: Int((blue * 255).rounded())
            )
        } else {
            var white: CGFloat = 0
            uiColor.getWhite(&white, alpha: &alpha)
            let channel = Int((white * 255).rounded())
            self.init(red: channel, green: channel, blue: channel)
        }
    }
}

#Preview {
    SettingsScreen()
        .environmentObject(MobileAppModel())
}
