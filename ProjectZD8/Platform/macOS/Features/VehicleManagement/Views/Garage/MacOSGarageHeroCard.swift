#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS Garage 詳細ペイン先頭の車両ヒーローカードです。
struct MacOSGarageHeroCard: View {
    /// 表示対象の車両プロフィールです。
    let vehicle: VehicleProfile
    /// 車両の接続・ログ集計です。
    let activity: VehicleActivitySummary
    /// 車種専用 PID の登録済み型式コードです。
    let specialModelCode: String?
    /// 検査名・満了日・残日数の表示書式に追従する環境のロケールです。
    @Environment(\.locale) private var locale
    /// 法定検査期限の当日判定に追従する環境のカレンダーです。
    @Environment(\.calendar) private var calendar

    /// 車両写真、名称、現在の計測対象バッジ、主要スペック・型式・検査期限を横並びで描画します。
    ///
    /// 責務: 選択中車両の主役情報を `DesignSurfaceStyle.contentCard` 内に整理して提示します。
    var body: some View {
        let modelCode = GaragePresentationContent.displayModelCode(for: vehicle)
        let inspectionPresentation = GaragePresentationContent.inspectionDeadlinePresentation(
            for: vehicle,
            calendar: calendar,
            locale: locale
        )
        return HStack(alignment: .center, spacing: DesignSpacingTokens.lg) {
            thumbnail
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                titleRow
                if let subtitle = GaragePresentationContent.subtitleText(for: vehicle) {
                    Text(subtitle)
                        .font(DesignTypographyTokens.callout)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                HStack(spacing: DesignSpacingTokens.sm) {
                    Text(GaragePresentationContent.displayIdentifierText(for: vehicle))
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textTertiary)
                        .textSelection(.enabled)
                    if let modelCode {
                        modelCodeBadge(modelCode)
                    }
                }
                if let inspectionPresentation {
                    MacOSVehicleInspectionBadge(presentation: inspectionPresentation)
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
            if let specialModelCode {
                VehicleModelBadge(modelCode: specialModelCode)
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 車両型式コードを等幅テキストで控えめに表示するバッジです。
    private func modelCodeBadge(_ modelCode: String) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text("garage.field.model_code")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Text(verbatim: modelCode)
                .designNumericFont(DesignTypographyTokens.caption.monospaced().weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, 2)
        .background(DesignColorTokens.backgroundSecondary, in: Capsule(style: DesignRadiusTokens.cornerStyle))
        .accessibilityIdentifier("macos-garage-model-code-\(vehicle.id.rawValue.uuidString)")
    }

    /// 車両写真または統一占位アイコンを表示するサムネイル枠です。
    private var thumbnail: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return Group {
            if let data = vehicle.photoData, let image = NSImage(data: data) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    DesignColorTokens.backgroundSecondary
                    Image(systemName: "car.side.fill")
                        .font(.title.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.accentCyan)
                }
            }
        }
        .frame(width: 144, height: 96)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1)
        }
        .accessibilityHidden(true)
    }

    /// 車両名称と計測対象バッジを並べる見出し行です。
    private var titleRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            titleText
                .font(DesignTypographyTokens.screenTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            if activity.isConnected {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Circle()
                        .fill(.white)
                        .frame(width: 6, height: 6)
                    Text("garage.detail.current_target")
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, DesignSpacingTokens.sm)
                .padding(.vertical, DesignSpacingTokens.xs)
                .background(
                    DesignColorTokens.connectedGreen,
                    in: Capsule(style: DesignRadiusTokens.cornerStyle)
                )
            }
        }
    }

    /// 車両表示名の解決結果を `Text` へ変換します。
    private var titleText: Text {
        switch GaragePresentationContent.displayTitle(for: vehicle) {
        case let .verbatim(text):
            Text(verbatim: text)
        case let .localizedKey(key):
            Text(LocalizedStringKey(key))
        }
    }
}
#endif
