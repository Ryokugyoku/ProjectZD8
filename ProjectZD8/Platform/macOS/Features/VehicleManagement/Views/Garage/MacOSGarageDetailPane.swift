#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS Garage の右ペインで選択車両のプロフィール・ログ実績・PID 構成・操作を表示します。
struct MacOSGarageDetailPane: View {
    /// 現在の車両管理状態です。
    let state: VehicleManagementState
    /// 右ペインに表示する選択中車両です。
    let selectedVehicle: VehicleProfile?
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void
    /// 削除確認の要求コールバックです。
    let onDelete: (VehicleProfile) -> Void
    /// 指定車両の全体解析ハブを開くコールバックです。
    let onOpenAnalysisHub: (VehicleID) -> Void
    /// 日時・数値・時間表記に追従する環境のロケールです。
    @Environment(\.locale) private var locale
    /// 法定検査期限の当日判定に追従する環境のカレンダーです。
    @Environment(\.calendar) private var calendar

    /// ステータスバナーと選択車両の詳細セクション群を中央寄せ最大幅レイアウトで描画します。
    ///
    /// 責務: `.grouped` Form スタイルの 3 セクション詳細と編集・PID 設定・削除導線を提供します。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xl) {
                MacOSGarageStatusBanner(state: state, send: send)
                if let vehicle = selectedVehicle {
                    vehicleDetailContent(for: vehicle)
                } else {
                    emptyDetailView
                }
            }
            .padding(DesignSpacingTokens.xl)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(DesignColorTokens.backgroundGrouped)
    }

    /// 選択中車両のヒーローカードと各情報セクションを構築します。
    ///
    /// 責務: 選択車両 1 台の識別情報・OBD ログ実績・PID 構成・操作をグループ化カードとして表示します。
    /// - Parameter vehicle: 表示対象の車両プロフィール。
    /// - Returns: 車両詳細ビュー。
    @ViewBuilder
    private func vehicleDetailContent(for vehicle: VehicleProfile) -> some View {
        let activity = state.activityByVehicleID[vehicle.id] ?? VehicleActivitySummary()
        let modelCode = state.specialPIDModelCodeByVehicleID[vehicle.id]

        MacOSGarageHeroCard(
            vehicle: vehicle,
            activity: activity,
            specialModelCode: modelCode
        )
        identitySection(for: vehicle)
        obdActivitySection(for: activity)
        pidConfigurationSection(for: vehicle, modelCode: modelCode)
        actionsSection(for: vehicle)
    }

    /// セクション 1「基本情報・識別情報」を構築します。
    ///
    /// 責務: 車両プロフィール内の識別子・メーカー・動力・諸元を 1pt 区切り線のリストカードに並べます。
    /// - Parameter vehicle: 表示対象の車両プロフィール。
    /// - Returns: 基本情報セクション。
    private func identitySection(for vehicle: VehicleProfile) -> some View {
        let identifierKey = GaragePresentationContent.identifierFieldLabelKey(for: vehicle, isVINEditable: false)
        let energyKey = vehicle.energySources.first.map {
            GaragePresentationContent.energyLabelKey(for: $0)
        }
        let modelCode = GaragePresentationContent.displayModelCode(for: vehicle)
        let inspectionPresentation = GaragePresentationContent.inspectionDeadlinePresentation(
            for: vehicle,
            calendar: calendar,
            locale: locale
        )
        return sectionGroup(titleKey: "garage.section.identity") {
            detailRow(
                labelKey: LocalizedStringKey(identifierKey),
                value: GaragePresentationContent.displayIdentifierText(for: vehicle),
                isNumeric: true
            )
            hairlineDivider
            detailRow(
                labelKey: "garage.field.manufacturer",
                valueKey: vehicle.manufacturer.isEmpty ? "garage.unknown_manufacturer" : nil,
                value: vehicle.manufacturer.isEmpty ? nil : vehicle.manufacturer
            )
            if let modelCode {
                hairlineDivider
                detailRow(labelKey: "garage.field.model_code", value: modelCode, isNumeric: true)
            }
            hairlineDivider
            detailRow(
                labelKey: "garage.field.engine_model",
                value: vehicle.engineModel.isEmpty ? "—" : vehicle.engineModel
            )
            hairlineDivider
            detailRow(
                labelKey: "garage.field.powertrain",
                valueKey: LocalizedStringKey(GaragePresentationContent.powertrainLabelKey(for: vehicle.powertrain))
            )
            if let energyKey {
                hairlineDivider
                detailRow(labelKey: "garage.field.energy", valueKey: LocalizedStringKey(energyKey))
            }
            if let year = vehicle.modelYear {
                hairlineDivider
                detailRow(labelKey: "garage.field.model_year", value: String(year), isNumeric: true)
            }
            if let tank = vehicle.tankCapacityLiters {
                hairlineDivider
                detailRow(
                    labelKey: "garage.field.tank",
                    value: tank.formatted(.number.precision(.fractionLength(0...1)).locale(locale)) + " L",
                    isNumeric: true
                )
            }
            if let inspectionPresentation {
                hairlineDivider
                inspectionDetailRow(presentation: inspectionPresentation)
            }
            if !vehicle.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                hairlineDivider
                detailRow(labelKey: "garage.field.note", value: vehicle.note)
            }
            hairlineDivider
            dateDetailRow(labelKey: "garage.field.updated_at", date: vehicle.updatedAt)
        }
    }

    /// 法定検査期限の満了日と 4 段階ステータスバッジを 1 行に表示する詳細行です。
    ///
    /// 責務: ロケールに応じた検査名を左端に、満了日・残日数バッジを右端に等幅数字で表示します。
    private func inspectionDetailRow(
        presentation: GaragePresentationContent.InspectionDeadlinePresentation
    ) -> some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.md) {
            Text(LocalizedStringKey(presentation.labelKey))
                .font(DesignTypographyTokens.body)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: DesignSpacingTokens.md)
            MacOSVehicleInspectionBadge(presentation: presentation)
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
    }

    /// セクション 2「OBD 接続・ログ実績」を構築します。
    ///
    /// 責務: 接続状態、記録セッション数、累計計測時間、最新走行距離、最終ログ日時を表示します。
    /// - Parameter activity: 対象車両の接続・ログ集計。
    /// - Returns: OBD 実績セクション。
    private func obdActivitySection(for activity: VehicleActivitySummary) -> some View {
        sectionGroup(titleKey: "garage.detail.section.obd") {
            HStack {
                Text("garage.detail.connection_status")
                    .font(DesignTypographyTokens.body)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer()
                Text(activity.isConnected ? "garage.connection.active" : "garage.detail.disconnected")
                    .font(DesignTypographyTokens.body.weight(.semibold))
                    .foregroundStyle(
                        activity.isConnected ? DesignColorTokens.connectedGreen : DesignColorTokens.textSecondary
                    )
            }
            .padding(.horizontal, DesignSpacingTokens.lg)
            .padding(.vertical, DesignSpacingTokens.md)

            hairlineDivider
            detailRow(
                labelKey: "garage.activity.sessions",
                valueKey: "garage.activity.session_count_value \(activity.sessionCount)",
                isNumeric: true
            )
            hairlineDivider
            detailRow(
                labelKey: "garage.activity.duration",
                value: GaragePresentationContent.durationText(activity.totalRecordedDuration, locale: locale),
                isNumeric: true
            )
            if let odometer = activity.latestOdometerKilometers {
                hairlineDivider
                detailRow(
                    labelKey: "garage.activity.odometer",
                    value: odometer.formatted(.number.precision(.fractionLength(0...1)).locale(locale)) + " km",
                    isNumeric: true
                )
            }
            hairlineDivider
            if let lastLoggedAt = activity.lastLoggedAt {
                dateDetailRow(labelKey: "garage.activity.last_log", date: lastLoggedAt)
            } else {
                detailRow(labelKey: "garage.activity.last_log", valueKey: "garage.activity.no_logs")
            }
        }
    }

    /// セクション 3「PID 構成」を構築します。
    ///
    /// 責務: 車種専用 PID 登録状況と「PID 設定を開く」操作行を表示します。
    /// - Parameters:
    ///   - vehicle: 対象の車両プロフィール。
    ///   - modelCode: 車種専用 PID 型式コード。
    /// - Returns: PID 構成セクション。
    private func pidConfigurationSection(for vehicle: VehicleProfile, modelCode: String?) -> some View {
        sectionGroup(titleKey: "garage.detail.section.pid") {
            if let modelCode {
                detailRow(
                    labelKey: "garage.detail.custom_pid",
                    valueKey: "garage.detail.custom_pid.registered \(modelCode)"
                )
            } else {
                detailRow(
                    labelKey: "garage.detail.custom_pid",
                    valueKey: "garage.detail.custom_pid.standard_only"
                )
            }
            hairlineDivider
            Button {
                send(.pidSettingsRequested(vehicle.id))
            } label: {
                HStack {
                    Text("garage.detail.pid_settings_open")
                        .font(DesignTypographyTokens.body.weight(.medium))
                        .foregroundStyle(DesignColorTokens.accentCyan)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.accentCyan)
                }
                .padding(.horizontal, DesignSpacingTokens.lg)
                .padding(.vertical, DesignSpacingTokens.md)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// 車両の全体解析ハブ・編集・削除操作セクションを構築します。
    ///
    /// 責務: 詳細ペイン末尾に全体解析ハブボタン、編集ボタン、破壊的削除ボタンを配置します。
    /// - Parameter vehicle: 対象の車両プロフィール。
    /// - Returns: 操作セクション。
    private func actionsSection(for vehicle: VehicleProfile) -> some View {
        sectionGroup(titleKey: "garage.detail.actions") {
            HStack(spacing: DesignSpacingTokens.md) {
                Button {
                    onOpenAnalysisHub(vehicle.id)
                } label: {
                    Label("analysis.hub.entry.button", systemImage: "chart.xyaxis.line")
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.accentCyan)
                .accessibilityIdentifier("macos-garage-analysis-hub-\(vehicle.id.rawValue.uuidString)")

                Button {
                    send(.editRequested(vehicle.id))
                } label: {
                    Label("garage.edit", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(.bordered)

                Spacer()

                Button(role: .destructive) {
                    onDelete(vehicle)
                } label: {
                    Label("garage.delete.action", systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .tint(DesignColorTokens.destructiveRed)
                .accessibilityIdentifier("macos-garage-delete-\(vehicle.id.rawValue.uuidString)")
            }
            .padding(.horizontal, DesignSpacingTokens.lg)
            .padding(.vertical, DesignSpacingTokens.md)
        }
    }

    /// 車両未登録時または未選択時の空状態です。
    @ViewBuilder
    private var emptyDetailView: some View {
        if state.vehicles.isEmpty {
            VStack(spacing: DesignSpacingTokens.lg) {
                ContentUnavailableView(
                    "garage.empty.title",
                    systemImage: "car.badge.gearshape",
                    description: Text("garage.empty.description")
                )
                Button {
                    send(.manualRegistrationRequested)
                } label: {
                    Label("garage.add_vehicle", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.accentCyan)
            }
            .frame(maxWidth: .infinity, minHeight: 280)
            .padding(DesignSpacingTokens.xl)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        } else {
            ContentUnavailableView("garage.detail.select_vehicle", systemImage: "car.side")
                .frame(maxWidth: .infinity, minHeight: 280)
                .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        }
    }

    /// 見出し付きの `.grouped` セクションカードを構築します。
    ///
    /// 責務: セクションタイトルと `DesignSurfaceStyle.contentCard` コンテナの体裁を統一します。
    /// - Parameters:
    ///   - titleKey: セクション見出しのローカライズキー。
    ///   - content: カード内部の行ビュー群。
    /// - Returns: セクションカードビュー。
    private func sectionGroup<Content: View>(
        titleKey: LocalizedStringKey,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text(titleKey)
                .font(DesignTypographyTokens.footnote.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .padding(.horizontal, DesignSpacingTokens.xs)
            VStack(spacing: 0) {
                content()
            }
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        }
    }

    /// キーと値のペアを表示する詳細行を構築します。
    ///
    /// 責務: ラベルと値（文字列またはローカライズキー）を左右整列で描画します。
    /// - Parameters:
    ///   - labelKey: 項目ラベルのローカライズキー。
    ///   - valueKey: 値のローカライズキー（`value` より優先）。
    ///   - value: 表示する文字列値。
    ///   - isNumeric: 等幅数字フォントを適用するかどうか。
    /// - Returns: 詳細行ビュー。
    private func detailRow(
        labelKey: LocalizedStringKey,
        valueKey: LocalizedStringKey? = nil,
        value: String? = nil,
        isNumeric: Bool = false
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.md) {
            Text(labelKey)
                .font(DesignTypographyTokens.body)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: DesignSpacingTokens.md)
            detailValueText(valueKey: valueKey, value: value, isNumeric: isNumeric)
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
    }

    /// 等幅数字の有無を切り替えて詳細行の値ビューを構築します。
    ///
    /// 責務: 数値・識別子には `.designNumericFont` を、通常テキストには標準本文フォントを適用します。
    /// - Parameters:
    ///   - valueKey: 値のローカライズキー。
    ///   - value: 表示する文字列値。
    ///   - isNumeric: 等幅数字フォントを適用するかどうか。
    /// - Returns: フォント適用済みの値ビュー。
    @ViewBuilder
    private func detailValueText(
        valueKey: LocalizedStringKey?,
        value: String?,
        isNumeric: Bool
    ) -> some View {
        if isNumeric {
            rawDetailValueText(valueKey: valueKey, value: value)
                .designNumericFont(DesignTypographyTokens.body)
        } else {
            rawDetailValueText(valueKey: valueKey, value: value)
                .font(DesignTypographyTokens.body)
        }
    }

    /// 値キーまたは文字列から共通テキスト装飾済みの詳細値ビューを生成します。
    ///
    /// 責務: `valueKey` を優先しつつ、`value` の右寄せ・テキスト選択可否を整えます。
    /// - Parameters:
    ///   - valueKey: 値のローカライズキー。
    ///   - value: 表示する文字列値。
    /// - Returns: 装飾済みの詳細値 `Text` ビュー。
    @ViewBuilder
    private func rawDetailValueText(
        valueKey: LocalizedStringKey?,
        value: String?
    ) -> some View {
        if let valueKey {
            Text(valueKey)
                .foregroundStyle(DesignColorTokens.textSecondary)
        } else if let value {
            Text(value)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }

    /// 日時フォーマットを表示する詳細行を構築します。
    ///
    /// 責務: 年月日時分を現在ロケールかつ等幅数字で整列表示します。
    /// - Parameters:
    ///   - labelKey: 項目ラベルのローカライズキー。
    ///   - date: 表示する日時。
    /// - Returns: 日時詳細行ビュー。
    private func dateDetailRow(labelKey: LocalizedStringKey, date: Date) -> some View {
        HStack {
            Text(labelKey)
                .font(DesignTypographyTokens.body)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: DesignSpacingTokens.md)
            Text(date, format: .dateTime.year().month().day().hour().minute().locale(locale))
                .designNumericFont(DesignTypographyTokens.body)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
    }

    /// 1pt の水平区切り線です。
    private var hairlineDivider: some View {
        Rectangle()
            .fill(DesignColorTokens.separator)
            .frame(height: 1)
    }
}
#endif
