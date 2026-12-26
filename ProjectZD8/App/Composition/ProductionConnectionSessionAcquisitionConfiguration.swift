import ZD8Domain

/// Production取得証拠へ適用する明示的な契約version authorityです。
nonisolated struct ProductionConnectionSessionAcquisitionConfiguration: Sendable {
    /// manifest構造versionです。
    let manifestVersion: Int
    /// GRDB readerが解釈するschema契約versionです。
    let schemaContractVersion: Int
    /// polling policy契約versionです。
    let pollingPolicyVersion: Int
    /// model入力変換契約versionです。
    let modelInputManifestVersion: Int
    /// formula canonicalization契約versionです。
    let formulaCanonicalizationVersion: Int

    /// Phase 4Gで承認されたProduction契約です。
    ///
    /// polling policy契約は、`tick` を応答駆動の周回番号と解釈する version 2 です。
    static let phase4G = ProductionConnectionSessionAcquisitionConfiguration(
        manifestVersion: 1,
        schemaContractVersion: 1,
        pollingPolicyVersion: 2,
        modelInputManifestVersion: 1,
        formulaCanonicalizationVersion: 1
    )

    /// 拡張PID（UDS 0x22）3段階ポーリングへ対応したPhase 5 Production契約です。
    ///
    /// polling policy契約は `.high` / `.normal` / `.low` の3階層ポーリングを適用する version 3 です。
    static let phase5 = ProductionConnectionSessionAcquisitionConfiguration(
        manifestVersion: 1,
        schemaContractVersion: 1,
        pollingPolicyVersion: 3,
        modelInputManifestVersion: 1,
        formulaCanonicalizationVersion: 1
    )

    /// `.normal` / `.low` の2スロット・インターリーブポーリングへ対応したPhase 6 Production契約です。
    ///
    /// polling policy契約はECUヘッダー順整列と非 `.high` 2スロット配分を適用する version 4 です。
    static let phase6 = ProductionConnectionSessionAcquisitionConfiguration(
        manifestVersion: 1,
        schemaContractVersion: 1,
        pollingPolicyVersion: 4,
        modelInputManifestVersion: 1,
        formulaCanonicalizationVersion: 1
    )

    /// 互換性検証で現行 reader が理解できる契約 version 集合です。
    static let supportedContractVersions = SupportedAcquisitionContractVersions(
        manifestVersions: [1],
        schemaContractVersions: [1],
        pollingPolicyVersions: [2, 3, 4],
        modelInputManifestVersions: [1]
    )

    /// 各version authorityを固定します。
    ///
    /// 責務: 取得証拠を解釈する5種類の独立versionを1件のProduction構成へまとめます。
    /// - Parameters:
    ///   - manifestVersion: manifest構造version。
    ///   - schemaContractVersion: schema契約version。
    ///   - pollingPolicyVersion: polling policy契約version。
    ///   - modelInputManifestVersion: model入力変換契約version。
    ///   - formulaCanonicalizationVersion: formula canonicalization契約version。
    init(
        manifestVersion: Int,
        schemaContractVersion: Int,
        pollingPolicyVersion: Int,
        modelInputManifestVersion: Int,
        formulaCanonicalizationVersion: Int
    ) {
        self.manifestVersion = manifestVersion
        self.schemaContractVersion = schemaContractVersion
        self.pollingPolicyVersion = pollingPolicyVersion
        self.modelInputManifestVersion = modelInputManifestVersion
        self.formulaCanonicalizationVersion = formulaCanonicalizationVersion
    }
}
