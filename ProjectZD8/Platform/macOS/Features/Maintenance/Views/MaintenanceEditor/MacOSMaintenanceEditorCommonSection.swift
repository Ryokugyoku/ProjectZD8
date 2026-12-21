#if os(macOS)
import SwiftUI
import ZD8Domain

/// 記録全体の共通欄です。日付、走行距離、実施者、費用、作業中、表題、メモを編集します。
struct MacOSMaintenanceEditorCommonSection: View {
    /// 現在の未保存入力です。
    let draft: MaintenanceEditorDraft
    /// 操作を Maintenance へ通知する処理です。
    let send: (MaintenanceAction) -> Void

    /// 共通欄を表にして並べます。
    ///
    /// 責務: 入力の変更を `draftChanged` へ接続します。
    var body: some View {
        GroupBox("maintenance.section.overview") {
            Grid(alignment: .leading, horizontalSpacing: DesignSpacingTokens.lg, verticalSpacing: DesignSpacingTokens.md) {
                GridRow {
                    Text("maintenance.field.performed_at")
                    DatePicker("", selection: bind(\.performedAt)).labelsHidden()
                }
                GridRow {
                    Text("maintenance.field.odometer")
                    TextField("", value: bind(\.odometerKilometers), format: .number)
                        .labelsHidden()
                        .designNumericFont(DesignTypographyTokens.body)
                        .frame(width: MacOSMaintenanceMetrics.numberFieldWidth)
                }
                GridRow { Text("maintenance.field.performer"); performer }
                GridRow {
                    Text("maintenance.field.total_cost")
                    TextField("", value: bind(\.totalCost), format: .number)
                        .labelsHidden()
                        .designNumericFont(DesignTypographyTokens.body)
                        .frame(width: MacOSMaintenanceMetrics.numberFieldWidth)
                }
                GridRow {
                    Text("maintenance.field.status")
                    Toggle("maintenance.status.in_progress", isOn: inProgress)
                }
                GridRow {
                    Text("maintenance.field.title_optional")
                    TextField("", text: bind(\.editedTitle)).labelsHidden()
                }
                GridRow {
                    Text("maintenance.field.notes")
                    TextField("", text: bind(\.notes), axis: .vertical).labelsHidden().lineLimit(3...10)
                }
            }
            .padding(DesignSpacingTokens.md)
        }
    }

    /// 実施者の選択と、店舗の名前の欄です。
    private var performer: some View {
        HStack {
            Picker("", selection: usesShop) {
                Text("maintenance.performer.self").tag(false)
                Text("maintenance.performer.shop").tag(true)
            }
            .labelsHidden().pickerStyle(.segmented).fixedSize()
            if MaintenanceRecordEditing.isShop(draft.performer) {
                TextField("maintenance.field.shop_name", text: Binding(
                    get: { MaintenanceRecordEditing.shopName(draft.performer) },
                    set: { changed(MaintenanceRecordEditing.performer(isShop: true, shopName: $0)) }
                ))
            }
        }
    }

    /// 実施者が店舗かを実施者の値へ接続します。
    private var usesShop: Binding<Bool> {
        Binding(
            get: { MaintenanceRecordEditing.isShop(draft.performer) },
            set: { changed(MaintenanceRecordEditing.performer(isShop: $0, shopName: "")) }
        )
    }

    /// 作業中かを記録の状態へ接続します。
    private var inProgress: Binding<Bool> {
        Binding(
            get: { MaintenanceRecordEditing.isInProgress(draft.status) },
            set: { value in
                var next = draft
                next.status = MaintenanceRecordEditing.status(isInProgress: value)
                send(.draftChanged(next))
            }
        )
    }

    /// 実施者の値を入力へ反映します。
    private func changed(_ performer: MaintenancePerformer) {
        var next = draft
        next.performer = performer
        send(.draftChanged(next))
    }

    /// 入力のプロパティを、変更を送る Binding へ接続します。
    private func bind<Value>(_ keyPath: WritableKeyPath<MaintenanceEditorDraft, Value>) -> Binding<Value> {
        MacOSMaintenanceBinding.make(draft, keyPath) { send(.draftChanged($0)) }
    }
}
#endif
