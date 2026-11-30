#if os(macOS)
import SwiftUI

/// 領域、部位、部品、作業の型の順に選ぶ部品選択です。
struct MacOSMaintenancePartSelector: View {
    /// 選択肢を引くカタログです。
    let catalog: MaintenanceCatalog
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics
    /// 部品と作業の型が決まった時の処理です。
    let onSelect: (MaintenanceCatalogPartID, MaintenanceWorkType) -> Void

    /// 選んだ領域です。
    @State private var area: MaintenanceCatalogArea?
    /// 選んだ部位です。
    @State private var section: MaintenanceCatalogSection?
    /// 選んだ部品です。作業の型を選ぶ段階で使います。
    @State private var part: MaintenanceCatalogPart?

    /// 現在の段階の一覧と戻るボタンを並べます。
    ///
    /// 責務: 選択の段階ごとに一覧を切り替えます。
    var body: some View {
        VStack(alignment: .leading, spacing: 8 * metrics.scale) {
            if area != nil {
                Button { goBack() } label: { Label("maintenance.picker.back", systemImage: "chevron.left") }
                    .buttonStyle(.link)
            }
            ScrollView {
                VStack(spacing: 6 * metrics.scale) { stageList }
            }
            .frame(height: metrics.partSelectorHeight)
        }
    }

    /// 現在の段階の選択肢です。
    @ViewBuilder
    private var stageList: some View {
        if let part {
            ForEach(part.workTypes, id: \.self) { type in
                row(key: type.localizationKey) { onSelect(part.id, type) }
            }
        } else if let section {
            ForEach(section.parts, id: \.id) { candidate in
                row(key: candidate.localizationKey) { self.part = candidate }
            }
        } else if let area {
            ForEach(area.sections, id: \.id) { candidate in
                row(key: candidate.localizationKey) { self.section = candidate }
            }
        } else {
            ForEach(catalog.areas, id: \.id) { candidate in
                row(key: candidate.localizationKey) { self.area = candidate }
            }
        }
    }

    /// 選択肢の1行です。
    private func row(key: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(LocalizedStringKey(key))
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(10 * metrics.scale)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 1つ前の段階へ戻します。
    private func goBack() {
        if part != nil {
            part = nil
        } else if section != nil {
            section = nil
        } else {
            area = nil
        }
    }
}
#endif
