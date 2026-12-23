#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone の OBD 識別確認画面で、OBD 未紐づけの既存車両へ識別情報を引き継ぐ選択セクションを表示します。
struct IOSExistingVehicleMergeSection: View {
    /// VIN・OBD 識別子が未設定の既存車両候補一覧です。
    let candidates: [VehicleProfile]
    /// 保存・マージ処理の実行中フラグです。
    let isPersistenceBusy: Bool
    /// 候補車両が選択されたときのコールバックです。
    let onSelectVehicle: (VehicleProfile) -> Void

    /// 候補が存在する場合のみ、ID・記録保持の案内と候補一覧カードを描画します。
    ///
    /// 責務: 手動登録済み車両へ観測識別子を統合して重複登録を防ぐ選択導線を提供します。
    var body: some View {
        if !candidates.isEmpty {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                sectionHeader
                candidatesCard
                Text("garage.identification.merge.description")
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            .accessibilityIdentifier("ios-existing-vehicle-merge-section")
        }
    }

    /// セクション見出しと処理中インジケータです。
    private var sectionHeader: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Label("garage.identification.merge.title", systemImage: "link.badge.plus")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            if isPersistenceBusy {
                HStack(spacing: DesignSpacingTokens.xs) {
                    ProgressView()
                        .controlSize(.small)
                    Text("garage.identification.merge.linking")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
        }
    }

    /// 未紐づけ候補車両を 1pt 区切り線で並べたカードです。
    private var candidatesCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(candidates.enumerated()), id: \.element.id) { index, vehicle in
                if index > 0 {
                    Rectangle()
                        .fill(DesignColorTokens.separator)
                        .frame(height: 1)
                }
                candidateRow(for: vehicle)
            }
        }
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 1 台分の候補車両選択行を構築します。
    ///
    /// 責務: 車両名称・型式・副題・紐づけアクションを 1 行の選択ボタンとして提示します。
    /// - Parameter vehicle: マージ候補の既存車両プロフィール。
    /// - Returns: 候補車両行ボタンビュー。
    private func candidateRow(for vehicle: VehicleProfile) -> some View {
        let modelCode = GaragePresentationContent.displayModelCode(for: vehicle)
        let subtitle = GaragePresentationContent.subtitleText(for: vehicle)
        return Button {
            onSelectVehicle(vehicle)
        } label: {
            HStack(spacing: DesignSpacingTokens.md) {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    titleText(for: vehicle)
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let modelCode {
                        HStack(spacing: DesignSpacingTokens.xs) {
                            Text("garage.field.model_code")
                                .font(DesignTypographyTokens.caption)
                                .foregroundStyle(DesignColorTokens.textSecondary)
                            Text(verbatim: modelCode)
                                .designNumericFont(DesignTypographyTokens.caption.monospaced().weight(.semibold))
                                .foregroundStyle(DesignColorTokens.textPrimary)
                        }
                    }
                    if let subtitle {
                        Text(subtitle)
                            .font(DesignTypographyTokens.footnote)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: DesignSpacingTokens.sm)
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text("garage.identification.merge.action")
                        .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    Image(systemName: "chevron.right")
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                }
                .foregroundStyle(DesignColorTokens.accentCyan)
            }
            .padding(DesignSpacingTokens.lg)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isPersistenceBusy)
        .opacity(isPersistenceBusy ? 0.55 : 1.0)
        .accessibilityIdentifier("ios-existing-vehicle-merge-\(vehicle.id.rawValue.uuidString)")
    }

    /// 車両表示名を `Text` へ変換します。
    private func titleText(for vehicle: VehicleProfile) -> Text {
        switch GaragePresentationContent.displayTitle(for: vehicle) {
        case let .verbatim(text):
            Text(verbatim: text)
        case let .localizedKey(key):
            Text(LocalizedStringKey(key))
        }
    }
}
#endif
