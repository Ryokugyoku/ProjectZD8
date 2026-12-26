import Foundation
import GRDB
import ZD8Domain

/// canonical比較に用いる完全manifestと開始microsecondの組です。
nonisolated struct CanonicalAcquisitionStart: Equatable {
    /// PID定義をService/PID順へ正規化した完全manifestです。
    let manifest: ConnectionSessionAcquisitionManifest
    /// Unix epochからの開始microsecondです。
    let startedAtMicroseconds: Int64
}

extension GRDBConnectionSessionAcquisitionRepository {
    /// 入力manifestと開始時刻をDB比較用のcanonical値へ変換します。
    ///
    /// 責務: PID snapshot順を除外し要求順とmicrosecond時刻を保持する比較値を生成します。
    /// - Parameters:
    ///   - manifest: canonical化する完全manifest。
    ///   - startedAt: canonical化する開始時刻。
    /// - Returns: DB readbackと比較できるcanonical開始aggregate。
    /// - Throws: semantic field欠落または時刻変換不能の場合は `.unavailable`。
    func canonicalStart(
        manifest: ConnectionSessionAcquisitionManifest,
        startedAt: Date
    ) throws -> CanonicalAcquisitionStart {
        guard let orderedRequestedPIDs = manifest.orderedRequestedPIDs else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        let sortedDefinitions = manifest.pidDefinitions.sorted(by: pidDefinitionPrecedes)
        let canonicalManifest = try ConnectionSessionAcquisitionManifest(
            manifestVersion: manifest.manifestVersion,
            applicationVersion: manifest.applicationVersion,
            schemaContractVersion: manifest.schemaContractVersion,
            pollingPolicyVersion: manifest.pollingPolicyVersion,
            orderedRequestedPIDs: orderedRequestedPIDs,
            pidDefinitions: sortedDefinitions,
            acquisitionPlatform: manifest.acquisitionPlatform,
            modelInputManifestVersion: manifest.modelInputManifestVersion,
            adapterProbeEvidence: manifest.adapterProbeEvidence
        )
        try validateComplete(manifest: canonicalManifest)
        return CanonicalAcquisitionStart(
            manifest: canonicalManifest,
            startedAtMicroseconds: try canonicalMicroseconds(for: startedAt)
        )
    }

    /// 新規開始aggregateを未確定から確定まで同じSQLite transactionへ挿入します。
    ///
    /// 責務: manifest、PID定義、要求順、開始境界を順に保存して最後にsealします。
    /// - Parameters:
    ///   - start: 保存するcanonical開始aggregate。
    ///   - sessionID: 親接続セッションのDB key。
    ///   - database: 現在のSQLite書込境界。
    /// - Throws: 挿入またはsealに失敗した場合のGRDBエラー。
    func insertStart(
        _ start: CanonicalAcquisitionStart,
        sessionID: String,
        database: Database
    ) throws {
        let manifest = start.manifest
        try makeManifestRecord(from: manifest, sessionID: sessionID).insert(database)
        for definition in manifest.pidDefinitions {
            try pidDefinitionRecord(definition, sessionID: sessionID).insert(database)
        }
        guard let orderedRequestedPIDs = manifest.orderedRequestedPIDs else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        for (ordinal, request) in orderedRequestedPIDs.requests.enumerated() {
            try Self.makeOrderedPIDRecord(
                sessionID: sessionID,
                ordinal: ordinal,
                request: request
            ).insert(database)
        }
        try ConnectionSessionAcquisitionRawBoundaryRecord(
            sessionID: sessionID,
            eventKind: "started",
            occurredAtMicroseconds: start.startedAtMicroseconds,
            endReason: nil
        ).insert(database)
        try database.execute(
            sql: "UPDATE connection_session_acquisition_manifests SET isSealed = 1 WHERE sessionID = ? AND isSealed = 0",
            arguments: [sessionID]
        )
        guard database.changesCount == 1 else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// DBの4表から完全なcanonical開始aggregateを読み取ります。
    ///
    /// 責務: 1件のsessionに属するsealed manifest、PID集合、要求順、開始境界を破損検知付きで復元します。
    /// - Parameters:
    ///   - sessionID: 読取対象の接続セッションID。
    ///   - database: 現在のSQLite読取境界。
    /// - Returns: 全行が未保存なら `nil`、完全保存ならcanonical aggregate。
    /// - Throws: 部分状態、decode不能、ordinal不連続では `.unavailable`。
    func readCanonicalStart(
        sessionID: ConnectionSessionID,
        database: Database
    ) throws -> CanonicalAcquisitionStart? {
        let key = databaseKey(for: sessionID)
        let manifestRecord = try ConnectionSessionAcquisitionManifestRecord.fetchOne(database, key: key)
        let definitions = try ConnectionSessionAcquisitionPIDDefinitionRecord
            .filter(Column("sessionID") == key)
            .order(Column("service"), Column("pid"), Column("headerKey"))
            .fetchAll(database)
        let ordered = try ConnectionSessionAcquisitionOrderedPIDRecord
            .filter(Column("sessionID") == key)
            .order(Column("ordinal"))
            .fetchAll(database)
        let boundaries = try boundaryRecords(sessionID: sessionID, database: database)
        try validateBoundarySequence(boundaries)
        guard let manifestRecord else {
            guard definitions.isEmpty, ordered.isEmpty, boundaries.isEmpty else {
                throw ConnectionSessionAcquisitionRepositoryError.unavailable
            }
            return nil
        }
        let started = try validatedSealedStart(
            manifestRecord: manifestRecord,
            boundaries: boundaries,
            ordered: ordered
        )
        let manifest = try buildDomainManifest(
            manifestRecord: manifestRecord,
            definitions: definitions,
            ordered: ordered
        )
        return CanonicalAcquisitionStart(manifest: manifest, startedAtMicroseconds: started.occurredAtMicroseconds)
    }

    /// 完全manifestから未seal親レコードを生成します。
    ///
    /// 責務: 必須versionとplatform列を検証し `ConnectionSessionAcquisitionManifestRecord` を組み立てます。
    /// - Parameters:
    ///   - manifest: 永続化対象の完全manifest。
    ///   - sessionID: 親接続セッションのDB key。
    /// - Returns: 未seal状態のmanifestレコード。
    /// - Throws: 必須field欠落時は `.unavailable`。
    private func makeManifestRecord(
        from manifest: ConnectionSessionAcquisitionManifest,
        sessionID: String
    ) throws -> ConnectionSessionAcquisitionManifestRecord {
        guard let manifestVersion = manifest.manifestVersion,
              let applicationVersion = manifest.applicationVersion,
              let schemaContractVersion = manifest.schemaContractVersion,
              let pollingPolicyVersion = manifest.pollingPolicyVersion,
              let acquisitionPlatform = manifest.acquisitionPlatform,
              let modelInputManifestVersion = manifest.modelInputManifestVersion else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        return ConnectionSessionAcquisitionManifestRecord(
            sessionID: sessionID,
            manifestVersion: manifestVersion,
            applicationMarketingVersion: applicationVersion.marketingVersion,
            applicationBuildVersion: applicationVersion.buildVersion,
            schemaContractVersion: schemaContractVersion,
            pollingPolicyVersion: pollingPolicyVersion,
            acquisitionPlatform: acquisitionPlatform.rawValue,
            modelInputManifestVersion: modelInputManifestVersion,
            adapterChipFamily: manifest.adapterProbeEvidence?.chipFamily.rawValue,
            adapterMonitorProbeOutcome: manifest.adapterProbeEvidence?.monitorProbeOutcome?.rawValue,
            isSealed: false
        )
    }

    /// seal済みmanifest・開始境界・要求順ordinal連続性を検証します。
    ///
    /// 責務: 読戻し時の破損状態や部分保存を拒否して開始境界行を返します。
    private func validatedSealedStart(
        manifestRecord: ConnectionSessionAcquisitionManifestRecord,
        boundaries: [ConnectionSessionAcquisitionRawBoundaryRecord],
        ordered: [ConnectionSessionAcquisitionOrderedPIDRecord]
    ) throws -> ConnectionSessionAcquisitionRawBoundaryRecord {
        guard manifestRecord.isSealed,
              let started = boundaries.first(where: { $0.eventKind == "started" }),
              boundaries.filter({ $0.eventKind == "started" }).count == 1,
              started.endReason == nil,
              ordered.enumerated().allSatisfy({ $0.offset == $0.element.ordinal }) else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        return started
    }

    /// 永続化行群から完全なDomain manifestを構築・検証します。
    ///
    /// 責務: PID定義・要求順・platform・adapter証跡を復元して完全性チェックを行います。
    private func buildDomainManifest(
        manifestRecord: ConnectionSessionAcquisitionManifestRecord,
        definitions: [ConnectionSessionAcquisitionPIDDefinitionRecord],
        ordered: [ConnectionSessionAcquisitionOrderedPIDRecord]
    ) throws -> ConnectionSessionAcquisitionManifest {
        let domainDefinitions = try definitions.map(makeDomainPIDDefinition)
        let requests = try ordered.map(Self.makeDomainOrderedRequest)
        let applicationVersion = try AcquisitionApplicationVersion(
            marketingVersion: manifestRecord.applicationMarketingVersion,
            buildVersion: manifestRecord.applicationBuildVersion
        )
        guard let platform = ConnectionSessionAcquisitionPlatform(rawValue: manifestRecord.acquisitionPlatform) else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        let manifest = try ConnectionSessionAcquisitionManifest(
            manifestVersion: manifestRecord.manifestVersion,
            applicationVersion: applicationVersion,
            schemaContractVersion: manifestRecord.schemaContractVersion,
            pollingPolicyVersion: manifestRecord.pollingPolicyVersion,
            orderedRequestedPIDs: try OrderedAcquisitionPIDSet(requests: requests),
            pidDefinitions: domainDefinitions,
            acquisitionPlatform: platform,
            modelInputManifestVersion: manifestRecord.modelInputManifestVersion,
            adapterProbeEvidence: try adapterProbeEvidence(from: manifestRecord)
        )
        try validateComplete(manifest: manifest)
        return manifest
    }

    /// Domain PID snapshotを完全な永続化行へ変換します。
    ///
    /// 責務: 1件の完全PID snapshotを範囲kindを明示したDB列へ変換します。
    private func pidDefinitionRecord(
        _ definition: AcquisitionPIDDefinitionSnapshot,
        sessionID: String
    ) throws -> ConnectionSessionAcquisitionPIDDefinitionRecord {
        guard let capabilitySupport = definition.capabilitySupport,
              let isCollectionEnabled = definition.isCollectionEnabled,
              let definitionRevision = definition.definitionRevision,
              let requiredByteCount = definition.requiredByteCount,
              let identity = definition.definitionIdentity,
              let unit = definition.unit,
              !unit.isEmpty,
              let validityRange = definition.validityRange else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        let rangeKind = validityRange.minimum == nil ? "notDeclared" : "inclusive"
        let header = definition.request.header.map(Int.init)
        return ConnectionSessionAcquisitionPIDDefinitionRecord(
            sessionID: sessionID,
            service: Int(definition.request.service),
            pid: Int(definition.request.pid),
            header: header,
            headerKey: header ?? -1,
            capabilitySupport: capabilitySupport.rawValue,
            isCollectionEnabled: isCollectionEnabled,
            definitionRevision: definitionRevision,
            requiredByteCount: requiredByteCount,
            formulaCanonicalizationVersion: identity.canonicalizationVersion,
            formulaExpression: identity.expression,
            unit: unit,
            validityRangeKind: rangeKind,
            minimumValue: validityRange.minimum,
            maximumValue: validityRange.maximum
        )
    }

    /// manifest行のアダプター判定列をDomainの証拠値へ復元します。
    ///
    /// 責務: チップ種別とATMA判定結果の安定文字列を検証し、未知値を黙って欠落扱いせず失敗へ変換します。
    private func adapterProbeEvidence(
        from record: ConnectionSessionAcquisitionManifestRecord
    ) throws -> AcquisitionAdapterProbeEvidence? {
        guard let storedChipFamily = record.adapterChipFamily else {
            guard record.adapterMonitorProbeOutcome == nil else {
                throw ConnectionSessionAcquisitionRepositoryError.unavailable
            }
            return nil
        }
        guard let chipFamily = OBDAdapterChipFamily(rawValue: storedChipFamily) else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        let probeOutcome: OBDMonitorProbeOutcome?
        if let storedOutcome = record.adapterMonitorProbeOutcome {
            guard let decoded = OBDMonitorProbeOutcome(rawValue: storedOutcome) else {
                throw ConnectionSessionAcquisitionRepositoryError.unavailable
            }
            probeOutcome = decoded
        } else {
            probeOutcome = nil
        }
        return AcquisitionAdapterProbeEvidence(chipFamily: chipFamily, monitorProbeOutcome: probeOutcome)
    }

    /// 永続化PID行をDomain snapshotへ復元します。
    ///
    /// 責務: 1件の検証済みPID定義recordを完全なDomain snapshotへ変換します。
    private func makeDomainPIDDefinition(
        _ record: ConnectionSessionAcquisitionPIDDefinitionRecord
    ) throws -> AcquisitionPIDDefinitionSnapshot {
        let request = try Self.makeDomainDefinitionRequest(record)
        guard let capability = AcquisitionPIDCapabilitySupport(rawValue: record.capabilitySupport) else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        let validityRange: AcquisitionPIDValidityRange
        switch record.validityRangeKind {
        case "notDeclared" where record.minimumValue == nil && record.maximumValue == nil:
            validityRange = .notDeclared
        case "inclusive":
            guard let minimum = record.minimumValue, let maximum = record.maximumValue else {
                throw ConnectionSessionAcquisitionRepositoryError.unavailable
            }
            validityRange = try .inclusive(minimum: minimum, maximum: maximum)
        default:
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        return try AcquisitionPIDDefinitionSnapshot(
            request: request,
            capabilitySupport: capability,
            isCollectionEnabled: record.isCollectionEnabled,
            definitionRevision: record.definitionRevision,
            requiredByteCount: record.requiredByteCount,
            definitionIdentity: try AcquisitionPIDDefinitionIdentity(
                canonicalizationVersion: record.formulaCanonicalizationVersion,
                expression: record.formulaExpression
            ),
            unit: record.unit,
            validityRange: validityRange
        )
    }

    /// manifestが新規保存に必要な全semantic fieldを持つことを検証します。
    ///
    /// 責務: legacy欠落を含むmanifestを新規GRDB保存対象から拒否します。
    private func validateComplete(manifest: ConnectionSessionAcquisitionManifest) throws {
        guard manifest.manifestVersion != nil,
              manifest.applicationVersion != nil,
              manifest.schemaContractVersion != nil,
              manifest.pollingPolicyVersion != nil,
              manifest.orderedRequestedPIDs != nil,
              manifest.acquisitionPlatform != nil,
              manifest.modelInputManifestVersion != nil else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        for definition in manifest.pidDefinitions {
            _ = try pidDefinitionRecord(definition, sessionID: "validation")
        }
    }

    /// PID snapshotのcanonical並び順を判定します。
    ///
    /// 責務: 2件のPID snapshotをService、PID昇順へ整列する比較結果を返します。
    private func pidDefinitionPrecedes(
        _ lhs: AcquisitionPIDDefinitionSnapshot,
        _ rhs: AcquisitionPIDDefinitionSnapshot
    ) -> Bool {
        Self.requestPrecedes(lhs.request, rhs.request)
    }
}
