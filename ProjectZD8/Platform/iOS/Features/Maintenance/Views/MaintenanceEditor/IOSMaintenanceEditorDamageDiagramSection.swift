#if os(iOS)
import SwiftUI
import ZD8Domain

/// 車の図で傷の場所を選ぶセクションです。
struct IOSMaintenanceEditorDamageDiagramSection: View {
    /// アプリ内言語設定から注入される現在のロケールです。
    @Environment(\.locale) private var locale
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing

    /// 車の図と、選んだ場所の名前を並べます。
    ///
    /// 責務: 図のタップを場所の入り切りとして送ります。
    var body: some View {
        Section("maintenance.damage.section.diagram") {
            IOSMaintenanceDamageDiagram(
                selectedLocations: locations,
                markers: [],
                onLocationTap: { editing.toggleDamageLocation($0) },
                onMarkerTap: nil
            )
            Text(selectedNames)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    /// 選んだ場所です。
    private var locations: [MaintenanceDamageLocation] {
        editing.draft.damage?.locations ?? []
    }

    /// 選んだ場所の名前の一覧です。未選択なら案内を出します。
    private var selectedNames: String {
        Self.selectedLocationNames(for: locations, locale: locale)
    }

    /// 選択された損傷場所の一覧表示文言を指定ロケールで生成します。
    ///
    /// 責務: 損傷場所が空のときは案内文言を返し、選択済みのときは `ListFormatter` に `locale` を設定して結合します。
    /// - Parameters:
    ///   - locations: 選択された損傷場所の配列。
    ///   - locale: 適用するロケール。
    /// - Returns: 選択場所の一覧文言または案内文言。
    nonisolated static func selectedLocationNames(
        for locations: [MaintenanceDamageLocation],
        locale: Locale
    ) -> String {
        guard !locations.isEmpty else {
            return String(localized: LocalizedStringResource("maintenance.damage.diagram.hint", locale: locale))
        }
        let localizedNames = locations.map {
            String(localized: LocalizedStringResource(String.LocalizationValue($0.localizationKey), locale: locale))
        }
        let formatter = ListFormatter()
        formatter.locale = locale
        return formatter.string(from: localizedNames) ?? localizedNames.joined(separator: ", ")
    }
}
#endif
