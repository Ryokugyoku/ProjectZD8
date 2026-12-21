import Foundation
import ZD8Domain

/// session取得manifestを作成する決定済みApplication入力です。
nonisolated struct CreateConnectionSessionAcquisitionManifestInput: Sendable {
    /// manifestを所有するsession識別子です。
    let sessionID: ConnectionSessionID
    /// 取得workflowが割り当てたpolling世代です。
    let generation: UInt
    /// manifest構造の明示versionです。
    let manifestVersion: Int
    /// polling方針の明示versionです。
    let pollingPolicyVersion: Int
    /// model入力変換契約の明示versionです。
    let modelInputManifestVersion: Int
    /// formula文字列の比較規則を示す明示versionです。
    let formulaCanonicalizationVersion: Int
    /// 取得開始時点のPID定義一覧です。
    let pidDefinitions: [OBDPIDDefinition]
    /// 取得開始時点のPID能力と収集選択一覧です。
    let pidCapabilities: [AcquisitionPIDCapabilityInput]
    /// policyが確定した要求順のService/PID一覧です。
    let orderedRequestedPIDs: [OBDPIDRequest]
    /// 初期化時に判定したアダプターのチップ種別とATMA判定結果です。判定結果がない場合は `nil` です。
    let adapterProbeEvidence: AcquisitionAdapterProbeEvidence?

    /// manifest作成へ渡す確定済み入力を保持します。
    ///
    /// 責務: session、世代、version、PID定義、能力、要求順、アダプター判定結果を推測のない作成要求へまとめます。
    /// - Parameters:
    ///   - sessionID: manifestを所有するsession識別子。
    ///   - generation: 取得workflowが割り当てたpolling世代。
    ///   - manifestVersion: manifest構造の明示version。
    ///   - pollingPolicyVersion: polling方針の明示version。
    ///   - modelInputManifestVersion: model入力変換契約の明示version。
    ///   - formulaCanonicalizationVersion: formula比較規則の明示version。
    ///   - pidDefinitions: 取得開始時点のPID定義一覧。
    ///   - pidCapabilities: 取得開始時点のPID能力と収集選択一覧。
    ///   - orderedRequestedPIDs: policyが確定した要求順のService/PID一覧。
    ///   - adapterProbeEvidence: 初期化時に判定したアダプター判定結果。判定結果がない場合は `nil`。
    init(
        sessionID: ConnectionSessionID,
        generation: UInt,
        manifestVersion: Int,
        pollingPolicyVersion: Int,
        modelInputManifestVersion: Int,
        formulaCanonicalizationVersion: Int,
        pidDefinitions: [OBDPIDDefinition],
        pidCapabilities: [AcquisitionPIDCapabilityInput],
        orderedRequestedPIDs: [OBDPIDRequest],
        adapterProbeEvidence: AcquisitionAdapterProbeEvidence? = nil
    ) {
        self.sessionID = sessionID
        self.generation = generation
        self.manifestVersion = manifestVersion
        self.pollingPolicyVersion = pollingPolicyVersion
        self.modelInputManifestVersion = modelInputManifestVersion
        self.formulaCanonicalizationVersion = formulaCanonicalizationVersion
        self.pidDefinitions = pidDefinitions
        self.pidCapabilities = pidCapabilities
        self.orderedRequestedPIDs = orderedRequestedPIDs
        self.adapterProbeEvidence = adapterProbeEvidence
    }

    /// 取得開始入力とmanifest契約versionから作成入力を組み立てます。
    ///
    /// 責務: Domain取得開始入力とmanifest version一式を1件のmanifest作成入力へ変換します。
    /// - Parameters:
    ///   - startInput: 定義、capability、基準要求順を含むDomain取得開始入力。
    ///   - sessionID: manifestを所有するsession識別子。
    ///   - versions: manifestへ記録する取得契約のversion一式。
    init(
        startInput: AcquisitionStartInput,
        sessionID: ConnectionSessionID,
        versions: AcquisitionManifestVersions
    ) {
        self.init(
            sessionID: sessionID,
            generation: startInput.generation,
            manifestVersion: versions.manifestVersion,
            pollingPolicyVersion: versions.pollingPolicyVersion,
            modelInputManifestVersion: versions.modelInputManifestVersion,
            formulaCanonicalizationVersion: versions.formulaCanonicalizationVersion,
            pidDefinitions: startInput.definitions,
            pidCapabilities: startInput.capabilities,
            orderedRequestedPIDs: startInput.orderedRequests,
            adapterProbeEvidence: startInput.adapterProbeEvidence
        )
    }
}
