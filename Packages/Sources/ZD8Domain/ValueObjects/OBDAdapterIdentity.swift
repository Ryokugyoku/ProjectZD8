/// アダプター識別コマンドの生応答と、そこから判定したチップ系統です。
nonisolated public struct OBDAdapterIdentity: Equatable, Sendable {
    /// `ATZ`へ返った未加工応答です。
    public let resetResponse: String
    /// `ATI`へ返った未加工応答です。
    public let identityResponse: String
    /// `STI`へ返った未加工応答です。
    public let stnIdentityResponse: String
    /// 生応答から判定したチップ系統です。
    public let chipFamily: OBDAdapterChipFamily

    /// 各項目を指定して `OBDAdapterIdentity` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        resetResponse: String,
        identityResponse: String,
        stnIdentityResponse: String,
        chipFamily: OBDAdapterChipFamily
    ) {
        self.resetResponse = resetResponse
        self.identityResponse = identityResponse
        self.stnIdentityResponse = stnIdentityResponse
        self.chipFamily = chipFamily
    }
}
