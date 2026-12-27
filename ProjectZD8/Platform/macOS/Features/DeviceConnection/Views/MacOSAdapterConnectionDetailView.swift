#if os(macOS)
import SwiftUI
import ZD8Domain

/// 検出したアダプター候補のシステム接続情報を表示します。
struct MacOSAdapterConnectionDetailView: View {
    /// 詳細を表示するアダプター候補です。
    let adapter: DiscoveredAdapter

    /// 同一候補が別の接続役割へ割り当て済みかどうかです。
    let hasAssignmentConflict: Bool

    /// 設定確定または設定中止をプレゼンテーションモデルへ通知します。
    let send: (MacOSSettingsAction) -> Void

    /// 現在適用中のロケールです。
    @Environment(\.locale) private var locale

    /// 候補の完全な識別情報と設定判断操作を提供します。
    ///
    /// 責務: 1件のアダプター候補について省略されていない接続情報と設定判断を描画します。
    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle()
                .fill(DesignColorTokens.separator)
                .frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                    detailsCard
                    noticeSection
                    if hasAssignmentConflict {
                        conflictBanner
                    }
                }
                .padding(DesignSpacingTokens.lg)
            }
            .scrollIndicators(.automatic)
            Rectangle()
                .fill(DesignColorTokens.separator)
                .frame(height: 1)
            footer
        }
        .background(DesignColorTokens.backgroundGrouped)
        .frame(
            minWidth: MacOSAdapterModalMetrics.detailMinWidth,
            idealWidth: MacOSAdapterModalMetrics.detailIdealWidth,
            maxWidth: MacOSAdapterModalMetrics.detailMaxWidth,
            minHeight: MacOSAdapterModalMetrics.detailMinHeight,
            idealHeight: MacOSAdapterModalMetrics.detailIdealHeight,
            maxHeight: MacOSAdapterModalMetrics.detailMaxHeight
        )
        .accessibilityIdentifier("macos-adapter-connection-details")
    }

    /// 詳細画面の見出し領域です。
    private var header: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Image(systemName: "info.circle.fill")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(width: MacOSAdapterModalMetrics.headerIconSize, height: MacOSAdapterModalMetrics.headerIconSize)
                .background(DesignColorTokens.accentCyan.opacity(0.14), in: DesignRadiusTokens.shape(DesignRadiusTokens.md))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("settings.adapter.details.title")
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(adapter.displayName)
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 0)
        }
        .padding(DesignSpacingTokens.lg)
        .background(DesignColorTokens.backgroundElevated)
    }

    /// 接続情報一式をグループ化カードとして描画します。
    private var detailsCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(Self.detailRows(for: adapter, locale: locale).enumerated()), id: \.element.id) { index, row in
                if index > 0 {
                    Rectangle().fill(DesignColorTokens.separatorSubtle).frame(height: 1)
                }
                detailRow(row)
            }
        }
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 設定操作に関する補足説明です。
    private var noticeSection: some View {
        Text("settings.adapter.details.notice")
            .font(DesignTypographyTokens.footnote)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// 別役割への重複割り当て警告バナーです。
    private var conflictBanner: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return Label {
            Text("settings.adapter.details.assignment_conflict")
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
        }
        .font(DesignTypographyTokens.footnote.weight(.semibold))
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.warningPeakOrange.opacity(0.10), in: shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.warningPeakOrange.opacity(0.35), lineWidth: 1)
        }
        .accessibilityIdentifier("macos-adapter-assignment-conflict")
    }

    /// 設定しない・設定するボタンを並べたフッターです。
    private var footer: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Button("settings.adapter.details.decline") {
                send(.inspectedAdapterDeclined)
            }
            .buttonStyle(.bordered)
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("macos-adapter-details-decline")

            Spacer(minLength: 0)

            Button("settings.adapter.details.confirm") {
                send(.inspectedAdapterConfirmed)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("macos-adapter-details-confirm")
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
        .background(DesignColorTokens.backgroundElevated)
    }

    /// 1件の接続情報をラベルと省略しない値の行として生成します。
    ///
    /// 責務: 1項目の接続情報を判別可能なラベル付き詳細行として描画します。
    /// - Parameter item: 表示対象の接続情報項目。
    /// - Returns: 長い識別子を選択して確認できる詳細行。
    private func detailRow(_ item: DetailRowItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.lg) {
            Text(LocalizedStringKey(item.titleKey))
                .font(DesignTypographyTokens.footnote.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .frame(width: MacOSAdapterModalMetrics.detailLabelWidth, alignment: .leading)

            Group {
                if item.monospaced {
                    Text(item.value)
                        .designNumericFont(DesignTypographyTokens.footnote.monospaced())
                } else {
                    Text(item.value)
                        .font(DesignTypographyTokens.footnote)
                }
            }
            .foregroundStyle(DesignColorTokens.textPrimary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
    }

    /// 詳細情報行1件分の表示データです。
    nonisolated struct DetailRowItem: Identifiable, Equatable, Sendable {
        /// 行の一意識別子です。
        let id: String
        /// 項目名のローカライズキーです。
        let titleKey: String
        /// 表示するシステム取得値です。
        let value: String
        /// 値を等幅フォントで表示するかどうかです。
        let monospaced: Bool
    }

    /// アダプター候補とロケールから表示対象の接続情報行一覧を構築します。
    ///
    /// 責務: 必須項目（メーカー/製品名の不明時フォールバック含む）と取得済みの任意項目を順序付き行配列へ変換します。
    /// - Parameters:
    ///   - adapter: 詳細表示対象のアダプター候補。
    ///   - locale: 不明文言および接続方式名の解決に用いるロケール。
    /// - Returns: 画面および単体テストで参照する詳細情報行の配列。
    nonisolated static func detailRows(for adapter: DiscoveredAdapter, locale: Locale) -> [DetailRowItem] {
        let unknown = unknownText(locale: locale)
        let transport = transportTitle(for: adapter.transportMode, locale: locale)
        var rows: [DetailRowItem] = [
            DetailRowItem(id: "transport", titleKey: "settings.adapter.details.transport", value: transport, monospaced: false),
            DetailRowItem(id: "manufacturer", titleKey: "settings.adapter.details.manufacturer", value: adapter.manufacturerName ?? unknown, monospaced: false),
            DetailRowItem(id: "product", titleKey: "settings.adapter.details.product", value: adapter.productName ?? unknown, monospaced: false),
            DetailRowItem(id: "identifier", titleKey: "settings.adapter.details.identifier", value: adapter.systemIdentifier, monospaced: true)
        ]
        if let serialNumber = adapter.serialNumber {
            rows.append(DetailRowItem(id: "serial", titleKey: "settings.adapter.details.serial", value: serialNumber, monospaced: true))
        }
        if let vendorIdentifier = adapter.vendorIdentifier {
            rows.append(DetailRowItem(id: "vendor_id", titleKey: "settings.adapter.details.vendor_id", value: vendorIdentifier, monospaced: true))
        }
        if let productIdentifier = adapter.productIdentifier {
            rows.append(DetailRowItem(id: "product_id", titleKey: "settings.adapter.details.product_id", value: productIdentifier, monospaced: true))
        }
        return rows
    }

    /// アダプター情報が不明な場合の表示文言を指定ロケールで返します。
    ///
    /// 責務: 製造元や製品名が取得できない項目に表示する不明ラベルを、指定ロケールで解決します。
    /// - Parameter locale: 文字列解決に適用するロケール。
    /// - Returns: ローカライズされた不明表示文字列。
    nonisolated static func unknownText(locale: Locale) -> String {
        String(localized: LocalizedStringResource("settings.adapter.details.unknown", locale: locale))
    }

    /// 接続方式の表示名称を指定ロケールで返します。
    ///
    /// 責務: アダプターの接続方式に対応する名称を、指定ロケールで解決します。
    /// - Parameters:
    ///   - mode: 表示対象のアダプター接続方式。
    ///   - locale: 文字列解決に適用するロケール。
    /// - Returns: ローカライズされた接続方式名称。
    nonisolated static func transportTitle(for mode: AdapterTransportMode, locale: Locale) -> String {
        switch mode {
        case .usb:
            String(localized: LocalizedStringResource("settings.adapter.transport.usb", locale: locale))
        case .bluetooth:
            String(localized: LocalizedStringResource("settings.adapter.transport.bluetooth", locale: locale))
        }
    }
}
#endif
