#if os(macOS)
import SwiftUI

/// 記録を選んでいない時に第 3 カラムへ出す案内カードです。
struct MacOSMaintenanceOverview: View {
    /// 最後に同期した日時です。
    let lastSynchronizedAt: Date?
    /// 選択車両が存在し新規作成可能かどうかです。
    let canCreate: Bool
    /// 新規作成シートを開く処理です。
    let onCreate: () -> Void

    /// `ContentUnavailableView` ベースの案内と最終同期日時・新規作成導線を表示します。
    ///
    /// 責務: 記録未選択時または空状態時の案内を第 3 カラム中央に描画します。
    var body: some View {
        VStack(spacing: DesignSpacingTokens.lg) {
            ContentUnavailableView(
                "maintenance.overview.title",
                systemImage: "wrench.and.screwdriver",
                description: Text("maintenance.overview.message")
            )
            if let lastSynchronizedAt {
                Label {
                    Text(lastSynchronizedAt, format: .dateTime.year().month().day().hour().minute())
                        .designNumericFont(DesignTypographyTokens.caption)
                } icon: {
                    Image(systemName: "checkmark.icloud.fill")
                        .foregroundStyle(DesignColorTokens.connectedGreen)
                }
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            }
            if canCreate {
                Button(action: onCreate) {
                    Label("maintenance.create", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.accentCyan)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 280)
        .padding(DesignSpacingTokens.xl)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }
}
#endif
