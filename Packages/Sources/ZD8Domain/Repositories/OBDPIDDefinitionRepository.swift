/// PID変換定義を永続化して識別子・型式単位で取得する能力です。
@MainActor
public protocol OBDPIDDefinitionRepository {
    /// 登録済みの全PID定義（廃止済み含む）を識別子順で取得します。
    ///
    /// 責務: 永続化されているPID定義一覧をService/PID/ヘッダーの昇順で返します。
    /// - Returns: 登録済みPID定義の一覧。
    /// - Throws: 永続読込に失敗した場合のリポジトリエラー。
    func definitions() throws -> [OBDPIDDefinition]

    /// 廃止されていない有効なPID定義一覧を取得します。
    ///
    /// 責務: `isDeprecated == false` のPID定義のみを識別子順で返します。
    /// - Returns: 有効なPID定義の一覧。
    /// - Throws: 永続読込に失敗した場合のリポジトリエラー。
    func activeDefinitions() throws -> [OBDPIDDefinition]

    /// 指定車両型式に一致する有効な車種専用PID定義一覧を取得します。
    ///
    /// 責務: 正規化型式コードが一致し `isDeprecated == false` の車種専用定義を返します。
    /// - Parameter modelCode: 正規化対象または正規化済みの車両型式コード。
    /// - Returns: 型式一致かつ有効な車種専用PID定義一覧。
    /// - Throws: 永続読込に失敗した場合のリポジトリエラー。
    func activeDefinitions(forVehicleModelCode modelCode: String) throws -> [OBDPIDDefinition]

    /// 定義の改訂番号が新しい場合だけ `definitionKey` 単位で登録または更新します。
    ///
    /// 責務: 1件のPID定義を8列正規化 `definitionKey` へ非破壊で保存し、改訂番号の後退を防ぎます。
    /// - Parameter definition: 保存する検証済みPID定義。
    /// - Throws: スキーマ制約または永続化に失敗した場合のリポジトリエラー。
    func upsert(_ definition: OBDPIDDefinition) throws

    /// 複数のPID定義を原子的に一括登録または更新します。
    ///
    /// 責務: バッチ取得したPID定義群を `definitionKey` 単位で一括保存します。
    /// - Parameter definitions: 保存する検証済みPID定義配列。
    /// - Throws: スキーマ制約または永続化に失敗した場合のリポジトリエラー。
    func upsertAll(_ definitions: [OBDPIDDefinition]) throws

    /// 指定Service/PID/送信ヘッダーの現在定義を取得します。
    ///
    /// 責務: 1件のService/PID/ヘッダー複合識別子に対応する現在定義を返します。
    /// - Parameters:
    ///   - service: OBD Service番号。
    ///   - pid: Service内PID番号（`0...65535`）。
    ///   - header: 送信先ECUヘッダー。標準PIDでは `nil`。
    /// - Returns: 登録済み定義。未登録の場合は `nil`。
    /// - Throws: 永続読込に失敗した場合のリポジトリエラー。
    func definition(service: UInt8, pid: UInt16, header: UInt16?) throws -> OBDPIDDefinition?
}

@MainActor
extension OBDPIDDefinitionRepository {
    /// 全件取得から廃止済み定義を除いた有効定義を返す既定実装です。
    ///
    /// 責務: 個別クエリ未実装リポジトリ向けに `!isDeprecated` フィルタを提供します。
    public func activeDefinitions() throws -> [OBDPIDDefinition] {
        try definitions().filter { !$0.isDeprecated }
    }

    /// 全件取得から指定型式に一致する有効な車種専用定義を返す既定実装です。
    ///
    /// 責務: 正規化型式コード照合と `!isDeprecated` フィルタを一貫適用します。
    public func activeDefinitions(forVehicleModelCode modelCode: String) throws -> [OBDPIDDefinition] {
        guard let normalized = VehicleConnectionMatchingPolicy().normalizedModelCode(modelCode) else {
            return []
        }
        return try activeDefinitions().filter { definition in
            guard let defCode = VehicleConnectionMatchingPolicy().normalizedModelCode(definition.vehicleModelCode) else {
                return false
            }
            return defCode == normalized
        }
    }

    /// 複数定義を順次 `upsert` する既定実装です。
    ///
    /// 責務: 一括書込未実装リポジトリ向けに全件順次更新を提供します。
    public func upsertAll(_ definitions: [OBDPIDDefinition]) throws {
        for definition in definitions {
            try upsert(definition)
        }
    }

    /// 送信ヘッダー省略（`nil`）で定義を取得する互換ラッパーです。
    ///
    /// 責務: 標準PID等の `header == nil` 照会を3引数契約へ委譲します。
    public func definition(service: UInt8, pid: UInt16) throws -> OBDPIDDefinition? {
        try definition(service: service, pid: pid, header: nil)
    }
}
