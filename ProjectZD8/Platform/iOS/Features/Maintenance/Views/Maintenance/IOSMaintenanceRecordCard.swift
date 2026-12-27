#if os(iOS)
import SwiftUI
import UIKit
import ZD8Domain

/// 整備記録 1 件の要約カードです。押すと編集を開始します。
struct IOSMaintenanceRecordCard: View {
    /// 表示する整備記録です。
    let record: MaintenanceRecord
    /// 部品の表示名キーを引くカタログです。
    let catalog: MaintenanceCatalog
    /// カードを押した時の処理です。
    let onSelect: () -> Void
    /// 表示言語と地域書式に追従するための環境ロケールです。
    @Environment(\.locale) private var locale

    /// アイコン、見出し、日付・距離・カテゴリバッジ・写真サムネイル・開示矢印を並べます。
    ///
    /// 責務: 記録 1 件を Apple HIG 26 Content Card として描画します。
    var body: some View {
        Button(action: onSelect) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
                leadingIcon
                details
                Spacer(minLength: DesignSpacingTokens.xs)
                Image(systemName: "chevron.right")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .padding(.top, DesignSpacingTokens.xs)
            }
            .padding(DesignSpacingTokens.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("ios-maintenance-record-\(record.id.rawValue.uuidString)")
    }

    /// 左側のアイコンバッジです。
    private var leadingIcon: some View {
        let color = iconColor
        return Image(systemName: record.isDamageReport ? "exclamationmark.triangle.fill" : "wrench.and.screwdriver.fill")
            .font(DesignTypographyTokens.callout.weight(.semibold))
            .foregroundStyle(color)
            .frame(width: IOSMaintenanceMetrics.recordIconSize, height: IOSMaintenanceMetrics.recordIconSize)
            .background(color.opacity(0.12), in: DesignRadiusTokens.shape(DesignRadiusTokens.md))
    }

    /// 左アイコンのセマンティックカラーです。
    private var iconColor: Color {
        record.damage?.status.iosColor ?? DesignColorTokens.accentCyan
    }

    /// 見出し・メタ情報・バッジ・写真サムネイル列です。
    private var details: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            IOSMaintenanceRecordHeadlineText(record: record, catalog: catalog)
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            metadataRow
            badgeRow
            photoPreviewStrip
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 日付・走行距離・費用を等幅数字で並べる折り返し可能な行です。
    private var metadataRow: some View {
        DesignFlowLayout(
            horizontalSpacing: DesignSpacingTokens.md,
            verticalSpacing: DesignSpacingTokens.xs,
            alignment: .top
        ) {
            Text(record.performedAt, format: .dateTime.year().month().day().locale(locale))
                .fixedSize(horizontal: false, vertical: true)
            if let kilometers = record.odometerKilometers {
                Text(
                    Measurement(value: kilometers, unit: UnitLength.kilometers),
                    format: .measurement(
                        width: .abbreviated,
                        usage: .asProvided,
                        numberFormatStyle: .number.precision(.fractionLength(0)).locale(locale)
                    ).locale(locale)
                )
                .fixedSize(horizontal: false, vertical: true)
            }
            if let cost = record.totalCost {
                Text(cost, format: .currency(code: Self.currencyCode(for: locale)).locale(locale))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .designNumericFont(DesignTypographyTokens.footnote)
        .foregroundStyle(DesignColorTokens.textSecondary)
    }

    /// ロケールに対応する通貨コードを返します。
    ///
    /// 責務: 指定ロケールの通貨識別子を解決し、未設定時は `"JPY"` へフォールバックします。
    /// - Parameter locale: 通貨解決に使うロケール。
    /// - Returns: ISO 4217 通貨コード。
    nonisolated static func currencyCode(for locale: Locale) -> String {
        locale.currency?.identifier ?? "JPY"
    }

    /// 領域・損傷状態・作業中・トルク完了の折り返し可能なバッジ行です。
    private var badgeRow: some View {
        let areaKey = MaintenancePresentationContent.primaryAreaLocalizationKey(for: record, catalog: catalog)
        let torque = MaintenancePresentationContent.torqueSummary(for: record)
        return DesignFlowLayout(
            horizontalSpacing: DesignSpacingTokens.xs,
            verticalSpacing: DesignSpacingTokens.xs,
            alignment: .center
        ) {
            if let areaKey {
                badgePill(
                    key: areaKey,
                    foreground: DesignColorTokens.accentCyan,
                    background: DesignColorTokens.accentCyan.opacity(0.12)
                )
            }
            if let status = record.damage?.status {
                badgePill(
                    key: status.localizationKey,
                    foreground: status.iosColor,
                    background: status.iosColor.opacity(0.12)
                )
            }
            if MaintenanceRecordEditing.isInProgress(record.status) {
                badgePill(
                    key: "maintenance.status.in_progress",
                    foreground: DesignColorTokens.warningPeakOrange,
                    background: DesignColorTokens.warningPeakOrange.opacity(0.14)
                )
            }
            if torque.totalCount > 0 {
                let isDone = torque.isAllChecked
                badgePill(
                    key: isDone ? "maintenance.torque.recorded_badge" : "maintenance.section.fasteners",
                    foreground: isDone ? DesignColorTokens.connectedGreen : DesignColorTokens.accentCyan,
                    background: (isDone ? DesignColorTokens.connectedGreen : DesignColorTokens.accentCyan).opacity(0.12)
                )
            }
        }
    }

    /// バッジピルを描画します。
    ///
    /// 責務: ローカライズ済みバッジ文言を折り返し可能なカプセル形状で描画します。
    private func badgePill(key: String, foreground: Color, background: Color) -> some View {
        Text(LocalizedStringKey(key))
            .font(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(foreground)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, 2)
            .background(background, in: Capsule(style: DesignRadiusTokens.cornerStyle))
    }

    /// 写真がある場合の小さなプレビューサムネイル行です。
    @ViewBuilder
    private var photoPreviewStrip: some View {
        if !record.photos.isEmpty {
            HStack(spacing: DesignSpacingTokens.sm) {
                ForEach(record.photos.prefix(3)) { photo in
                    thumbnailBox(for: photo)
                }
                if record.photos.count > 3 {
                    Text("+\(record.photos.count - 3)")
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            .padding(.top, DesignSpacingTokens.xs)
        }
    }

    /// 1 枚の小さな一覧サムネイルです。
    @ViewBuilder
    private func thumbnailBox(for photo: MaintenancePhoto) -> some View {
        let size = IOSMaintenanceMetrics.listPhotoThumbnailSize
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        if let image = UIImage(data: photo.data), !photo.data.isEmpty {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(shape)
        } else {
            Image(systemName: "photo")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
                .frame(width: size, height: size)
                .background(DesignColorTokens.backgroundSecondary, in: shape)
        }
    }
}
#endif
