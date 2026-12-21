import Foundation
import ZD8Domain

/// iOS / macOS 共通で Garage 画面の表示判定・整形・検索を担う SwiftUI 非依存の純粋ロジックです。
struct GaragePresentationContent {
    /// ガレージ上部の集計サマリー表示値です。
    struct SummaryMetrics: Equatable, Sendable {
        /// 登録車両台数です。
        let vehicleCount: Int
        /// 全車両の累計セッション件数です。
        let totalSessionCount: Int
        /// 現在接続中の車両台数です。
        let connectedCount: Int
    }

    /// 車両名称のフォールバック表現です。
    enum VehicleDisplayTitle: Equatable, Sendable {
        /// 入力済みの名称または識別子文字列をそのまま表示します。
        case verbatim(String)
        /// 名称も識別子も空の場合に用いるローカライズキーです。
        case localizedKey(String)
    }

    /// ガレージ一覧上部に表示するステータスバナー種別です。
    enum StatusBanner: Equatable, Sendable {
        /// 同期・削除・PID 設定・識別などのエラー表示です。
        case error(key: String, diagnosticCode: String?)
        /// OBD 車両識別の実行中表示です。
        case identifying
        /// 接続対象確定直後のハンドオフ表示です。
        case readyToConnect(identifier: String)
        /// 一覧同期中表示です。
        case loading
        /// 同期完了表示です。
        case synced
    }

    /// 未登録車両として接続中に表示する途中登録案内バナーです。
    struct UnregisteredConnectionBanner: Equatable, Sendable {
        /// 接続中の OBD 観測から取得できた代表識別子です。
        let identifier: String?
    }

    /// 動力区分ごとのローカライズキー対応表です。
    private static let powertrainKeys: [VehiclePowertrainKind: String] = [
        .combustion: "garage.powertrain.combustion",
        .hybrid: "garage.powertrain.hybrid",
        .plugInHybrid: "garage.powertrain.plugInHybrid",
        .batteryElectric: "garage.powertrain.batteryElectric",
        .fuelCell: "garage.powertrain.fuelCell",
        .other: "garage.powertrain.other"
    ]

    /// エネルギー種別ごとのローカライズキー対応表です。
    private static let energyKeys: [VehicleEnergySource: String] = [
        .gasolinePremium: "garage.energy.gasolinePremium",
        .gasolineRegular: "garage.energy.gasolineRegular",
        .gasoline: "garage.energy.gasoline",
        .diesel: "garage.energy.diesel",
        .lpg: "garage.energy.lpg",
        .cng: "garage.energy.cng",
        .hydrogen: "garage.energy.hydrogen",
        .electricity: "garage.energy.electricity",
        .other: "garage.energy.other"
    ]

    /// 登録車両配列と車両別活動集計からサマリー数値を算出します。
    ///
    /// 責務: 登録台数、総セッション数、接続中台数を 1 つの純粋値へ集約します。
    /// - Parameters:
    ///   - vehicles: 登録車両一覧。
    ///   - activityByVehicleID: 車両 ID ごとの接続・ログ集計。
    /// - Returns: 算出済みのサマリー集計。
    static func summaryMetrics(
        vehicles: [VehicleProfile],
        activityByVehicleID: [VehicleID: VehicleActivitySummary]
    ) -> SummaryMetrics {
        let totalSessionCount = vehicles.reduce(0) { partial, vehicle in
            partial + (activityByVehicleID[vehicle.id]?.sessionCount ?? 0)
        }
        let connectedCount = vehicles.reduce(0) { partial, vehicle in
            partial + ((activityByVehicleID[vehicle.id]?.isConnected == true) ? 1 : 0)
        }
        return SummaryMetrics(
            vehicleCount: vehicles.count,
            totalSessionCount: totalSessionCount,
            connectedCount: connectedCount
        )
    }

    /// 車両カードや詳細見出しへ表示する名称を解決します。
    ///
    /// 責務: 車両名が空なら識別子へ、両方空なら名称未設定キーへフォールバックします。
    /// - Parameter vehicle: 表示対象の車両プロフィール。
    /// - Returns: 解決済みの表示タイトル種別。
    static func displayTitle(for vehicle: VehicleProfile) -> VehicleDisplayTitle {
        let trimmedName = vehicle.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty {
            return .verbatim(trimmedName)
        }
        let trimmedIdentifier = vehicle.displayIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedIdentifier.isEmpty {
            return .verbatim(trimmedIdentifier)
        }
        return .localizedKey("garage.unnamed_vehicle")
    }

    /// 車両のメーカー・エンジン型式・年式を 1 行の副題へ整形します。
    ///
    /// 責務: 空でない補足属性だけを中点区切りで結合し、すべて空なら `nil` を返します。
    /// - Parameter vehicle: 表示対象の車両プロフィール。
    /// - Returns: 結合された副題文字列。項目がすべて未設定の場合は `nil`。
    static func subtitleText(for vehicle: VehicleProfile) -> String? {
        var parts: [String] = []
        let manufacturer = vehicle.manufacturer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !manufacturer.isEmpty {
            parts.append(manufacturer)
        }
        let engine = vehicle.engineModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !engine.isEmpty {
            parts.append(engine)
        }
        if let modelYear = vehicle.modelYear {
            parts.append(String(modelYear))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }

    /// 指定された Locale に対応するローカライズ済みバンドルを解決します。
    ///
    /// 責務: カスタムバンドルまたはシステム設定追従時は基準バンドルを返し、`.main` かつ明示 Locale 指定時は一致する `.lproj` バンドルを返します。
    /// - Parameters:
    ///   - locale: 解決対象の Locale。
    ///   - baseBundle: 基準とするバンドル。既定は `.main` です。
    /// - Returns: 文言解決に使用する `Bundle`。
    nonisolated static func resolvedBundle(for locale: Locale, baseBundle: Bundle = .main) -> Bundle {
        guard baseBundle == .main else {
            return baseBundle
        }
        if locale == .autoupdatingCurrent || locale == .current {
            return baseBundle
        }
        var preferences = [locale.identifier]
        if let languageCode = locale.language.languageCode?.identifier,
           !preferences.contains(languageCode) {
            preferences.append(languageCode)
        }
        guard let match = Bundle.preferredLocalizations(
            from: baseBundle.localizations,
            forPreferences: preferences
        ).first,
              let path = baseBundle.path(forResource: match, ofType: "lproj"),
              let lprojBundle = Bundle(path: path) else {
            return baseBundle
        }
        return lprojBundle
    }

    /// 累積記録秒数を現在ロケールに応じた短い時間表記へ変換します。
    ///
    /// 責務: 非負の秒数を 1 時間以上は時分、1 時間未満は分のみのロケール対応表記へ整形します。
    /// - Parameters:
    ///   - duration: 累積記録秒数。
    ///   - locale: 整形に使うロケール。既定は現在の自動更新ロケールです。
    /// - Returns: ロケールに応じた時分または分の表記文字列。
    static func durationText(_ duration: TimeInterval, locale: Locale = .autoupdatingCurrent) -> String {
        let clamped = max(0, duration)
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let formatter = DateComponentsFormatter()
        formatter.calendar = calendar
        formatter.allowedUnits = clamped >= 3_600 ? [.hour, .minute] : [.minute]
        formatter.unitsStyle = .short
        formatter.zeroFormattingBehavior = .pad
        if let formatted = formatter.string(from: clamped) {
            return formatted
        }
        return resolvedBundle(for: locale).localizedString(forKey: "garage.duration.zero", value: nil, table: nil)
    }

    /// 検索クエリに一致する車両一覧へ絞り込みます。
    ///
    /// 責務: 車両名・メーカー・エンジン型式・VIN・OBD 識別子を対象に大文字小文字を区別せず検索します。
    /// - Parameters:
    ///   - vehicles: 検索元の車両一覧。
    ///   - query: ユーザー入力の検索語。
    /// - Returns: 一致した車両配列。検索語が空の場合は元の配列を返します。
    static func filteredVehicles(_ vehicles: [VehicleProfile], query: String) -> [VehicleProfile] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return vehicles }
        return vehicles.filter { vehicle in
            let fields = [
                vehicle.name,
                vehicle.manufacturer,
                vehicle.engineModel,
                vehicle.vin,
                vehicle.obdIdentifier ?? ""
            ]
            return fields.contains { $0.localizedCaseInsensitiveContains(trimmed) }
        }
    }

    /// エディタ画面で VIN 入力欄を編集可能にするべきかを判定します。
    ///
    /// 責務: Garage からの手動追加新規登録時のみ VIN 編集を許可し、OBD 識別由来や既存編集時は読み取り専用にします。
    /// - Parameters:
    ///   - isRegistration: 新規登録フローかどうか。
    ///   - registrationOrigin: 新規登録の開始導線。
    /// - Returns: VIN 編集を許可する場合は `true`。
    static func isVINEditable(
        isRegistration: Bool,
        registrationOrigin: VehicleManagementState.RegistrationOrigin?
    ) -> Bool {
        isRegistration && registrationOrigin == .garageManual
    }

    /// エディタ・詳細画面で表示する車両識別子ラベルのローカライズキーを返します。
    ///
    /// 責務: VIN 編集可否と非 VIN OBD 識別子の有無から適切なラベルキーを選択します。
    /// - Parameters:
    ///   - vehicle: 対象の車両プロフィール。
    ///   - isVINEditable: VIN 手動入力モードかどうか。
    /// - Returns: 識別子ラベルのローカライズキー。
    static func identifierFieldLabelKey(for vehicle: VehicleProfile, isVINEditable: Bool) -> String {
        if isVINEditable {
            return "garage.field.vin"
        }
        let hasOBDIdentifier = !(vehicle.obdIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        return vehicle.vin.isEmpty && hasOBDIdentifier ? "garage.field.obd_identifier" : "garage.field.vin"
    }

    /// 車両識別子または未設定時の代替文字列を返します。
    ///
    /// 責務: 空文字をダッシュ記号へ正規化し、表示面の一貫性を保ちます。
    /// - Parameter vehicle: 表示対象の車両プロフィール。
    /// - Returns: 表示用の識別子文字列。
    static func displayIdentifierText(for vehicle: VehicleProfile) -> String {
        let trimmed = vehicle.displayIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "—" : trimmed
    }

    /// エディタのプレビュー表示に使う車両識別子文字列を返します。
    ///
    /// 責務: VIN 手動入力モードでは入力中の VIN（大文字・前後空白除去後）を優先し、空文字時はダッシュ記号を返します。
    /// - Parameters:
    ///   - vehicle: 編集中の車両プロフィール。
    ///   - isVINEditable: VIN 手動入力モードかどうか。
    ///   - vinInput: ユーザーが入力中の VIN 文字列。
    /// - Returns: プレビュー表示用の識別子文字列。
    static func editorPreviewIdentifierText(
        for vehicle: VehicleProfile,
        isVINEditable: Bool,
        vinInput: String
    ) -> String {
        if isVINEditable {
            let trimmed = vinInput.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            return trimmed.isEmpty ? "—" : trimmed
        }
        return displayIdentifierText(for: vehicle)
    }

    /// 動力区分に対応するローカライズキーを返します。
    ///
    /// 責務: `VehiclePowertrainKind` を iOS / macOS 共通の翻訳キーへ変換します。
    /// - Parameter kind: 動力区分。
    /// - Returns: ローカライズキー。
    static func powertrainLabelKey(for kind: VehiclePowertrainKind) -> String {
        powertrainKeys[kind] ?? "garage.powertrain.other"
    }

    /// エネルギー種別に対応するローカライズキーを返します。
    ///
    /// 責務: `VehicleEnergySource` を iOS / macOS 共通の翻訳キーへ変換します。
    /// - Parameter source: エネルギー種別。
    /// - Returns: ローカライズキー。
    static func energyLabelKey(for source: VehicleEnergySource) -> String {
        energyKeys[source] ?? "garage.energy.other"
    }

    /// 現在の車両管理状態からガレージ一覧上部に表示すべきステータスバナーを解決します。
    ///
    /// 責務: エラー・識別中・接続準備・読込中・同期済みの優先順位を一元管理します。
    /// - Parameter state: 現在の車両管理状態。
    /// - Returns: 表示すべきバナー種別。表示不要時は `nil`。
    static func statusBanner(for state: VehicleManagementState) -> StatusBanner? {
        if let failureKey = state.failureKey {
            return .error(key: failureKey, diagnosticCode: state.identificationFailureStage?.diagnosticCode)
        }
        if state.phase == .identifying {
            return .identifying
        }
        if state.phase == .readyToConnect, let vehicle = state.connectionVehicle {
            return .readyToConnect(identifier: displayIdentifierText(for: vehicle))
        }
        if state.phase == .loading {
            return .loading
        }
        if state.hasLoadedVehicles {
            return .synced
        }
        return nil
    }

    /// 未登録車両として接続中である場合の途中登録案内バナーを解決します。
    ///
    /// 責務: 進行中の未登録接続識別情報があり、識別・登録中でなければ案内バナーを返します。
    /// - Parameter state: 現在の車両管理状態。
    /// - Returns: 途中登録バナー。不要時は `nil`。
    static func unregisteredConnectionBanner(for state: VehicleManagementState) -> UnregisteredConnectionBanner? {
        guard let snapshot = state.activeUnregisteredIdentification,
              state.phase == .idle || state.phase == .readyToConnect else {
            return nil
        }
        let identifier = snapshot.vin ?? snapshot.obdIdentifier
        let trimmed = identifier?.trimmingCharacters(in: .whitespacesAndNewlines)
        return UnregisteredConnectionBanner(identifier: (trimmed?.isEmpty == false) ? trimmed : nil)
    }

    /// 現在の入力状態でプロフィール保存操作を実行できるかを返します。
    ///
    /// 責務: 車両名の必須入力チェックと保存中二重送信防止を統合します。
    /// - Parameters:
    ///   - name: 入力中の車両名称。
    ///   - isSaving: 保存処理中かどうか。
    /// - Returns: 保存ボタンを有効にする場合は `true`。
    static func canSaveProfile(name: String, isSaving: Bool) -> Bool {
        !isSaving && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
