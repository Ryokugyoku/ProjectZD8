import Foundation
import ZD8Domain

/// `SessionLogAnalysisModel` におけるオンデバイス AI サマリー生成・環境読込・世代検証・タスク破棄を担当します。
extension SessionLogAnalysisModel {
    /// 実行中の AI サマリー生成タスクを停止し、世代番号を進めて過去の生成結果を無効化します。
    ///
    /// 責務: アカウント切替・セッション変更・表示終了時に残存する非同期 AI 生成を確実にキャンセルして破棄します。
    func resetNarrativeWork() {
        narrativeTask?.cancel()
        narrativeTask = nil
        narrativeGeneration &+= 1
    }

    /// 読込完了時に AI ポートが注入済みかつ時系列が存在する場合のみ自動生成を開始します。
    ///
    /// 責務: `narrativePort == nil` の従来構成へ副作用を与えず、注入環境でのみ自動サマリー生成を起動します。
    func startNarrativeGenerationIfNeeded() {
        guard narrativePort != nil, !state.timeline.isEmpty else { return }
        beginNarrativeGeneration()
    }

    /// 画面操作からの AI サマリー生成または再試行要求を処理します。
    ///
    /// 責務: `.loaded` かつ観察結果が確定済みで生成中でない場合のみ、AI サマリー生成タスクを開始します。
    func requestNarrative() {
        guard narrativePort != nil,
              accountIdentifier != nil,
              state.phase == .loaded,
              state.observation != nil else { return }
        guard state.narrativePhase != .generating else { return }
        beginNarrativeGeneration()
    }

    /// 保存済みの走行環境スナップショットが存在する場合のみ安全に読み込みます。
    ///
    /// 責務: 外部通信を伴わない `loadSaved` のみを呼び出し、取得できた場合のみスナップショットを返します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション ID。
    ///   - accountIdentifier: 現在のアカウント識別子。
    /// - Returns: 保存済みの環境スナップショット。未注入・未保存・取得不能時は `nil`。
    func loadSavedEnvironmentSnapshot(
        sessionID: ConnectionSessionID,
        accountIdentifier: String?
    ) async -> DrivingEnvironmentSnapshot? {
        guard let environmentPort, let accountIdentifier else { return nil }
        let result = await environmentPort.loadSaved(sessionID: sessionID, accountIdentifier: accountIdentifier)
        if case let .available(snapshot) = result {
            return snapshot
        }
        return nil
    }

    /// 新しい世代番号で AI サマリー生成タスクを開始します。
    ///
    /// 責務: 既存生成タスクのキャンセル・二重＋生成世代の固定・`.generating` 遷移を一括実行します。
    private func beginNarrativeGeneration() {
        guard let narrativePort,
              let accountID = accountIdentifier,
              let sessionID = state.sessionID,
              let observation = state.observation else { return }
        narrativeTask?.cancel()
        narrativeGeneration &+= 1
        let expectedNarrativeGeneration = narrativeGeneration
        let expectedAccountGeneration = accountGeneration
        let expectedLoadGeneration = loadGeneration
        let vehicleID = currentSession?.vehicle?.id
        applyNarrativePhase(.generating)
        let taskID = UUID()
        let task = Task { [weak self] in
            defer { self?.activeTasks[taskID] = nil }
            await self?.runNarrativeGeneration(
                narrativePort: narrativePort,
                accountIdentifier: accountID,
                sessionID: sessionID,
                vehicleID: vehicleID,
                observation: observation,
                expectedAccountGeneration: expectedAccountGeneration,
                expectedLoadGeneration: expectedLoadGeneration,
                expectedNarrativeGeneration: expectedNarrativeGeneration
            )
        }
        activeTasks[taskID] = task
        narrativeTask = task
    }

    /// 車両一般分類を取得し、PII 遮断入力を組み立てて AI サマリー生成を実行します。
    ///
    /// 責務: 各 `await` 境界でセッションと全世代番号を検証し、古い結果を破棄しつつ生成結果を状態へ反映します。
    private func runNarrativeGeneration(
        narrativePort: any SessionAnalysisNarrativePort,
        accountIdentifier: String,
        sessionID: ConnectionSessionID,
        vehicleID: VehicleID?,
        observation: SessionTelemetryObservation,
        expectedAccountGeneration: UInt,
        expectedLoadGeneration: UInt,
        expectedNarrativeGeneration: UInt
    ) async {
        defer {
            if narrativeGeneration == expectedNarrativeGeneration {
                narrativeTask = nil
            }
        }
        await Task.yield()
        guard isCurrentNarrativeSession(
            sessionID,
            accountGeneration: expectedAccountGeneration,
            loadGeneration: expectedLoadGeneration,
            narrativeGeneration: expectedNarrativeGeneration
        ) else { return }

        let vehicleProfile = await loadVehicleProfileIfNeeded(
            vehicleID: vehicleID,
            accountIdentifier: accountIdentifier
        )
        guard isCurrentNarrativeSession(
            sessionID,
            accountGeneration: expectedAccountGeneration,
            loadGeneration: expectedLoadGeneration,
            narrativeGeneration: expectedNarrativeGeneration
        ) else { return }

        let input = SessionLogObservationBuilder.makeNarrativeInput(
            from: observation,
            vehicleProfile: vehicleProfile
        )
        let result = await narrativePort.generateSessionNarrative(from: input)
        guard isCurrentNarrativeSession(
            sessionID,
            accountGeneration: expectedAccountGeneration,
            loadGeneration: expectedLoadGeneration,
            narrativeGeneration: expectedNarrativeGeneration
        ) else { return }

        switch result {
        case let .available(narrative):
            applyNarrativePhase(.available(narrative))
        case let .unavailable(reason):
            applyNarrativePhase(.unavailable(reason))
        }
    }

    /// 車両 ID と車両リポジトリが利用可能な場合のみ、削除墓石を除いた登録車両を読み込みます。
    ///
    /// 責務: 車両一般分類の解決のみを目的とし、読込失敗時も `nil` として AI 生成自体は継続可能にします。
    private func loadVehicleProfileIfNeeded(
        vehicleID: VehicleID?,
        accountIdentifier: String
    ) async -> VehicleProfile? {
        guard let vehicleRepository, let vehicleID else { return nil }
        guard let vehicles = try? await vehicleRepository.loadVehicles(for: accountIdentifier) else {
            return nil
        }
        return vehicles.first { $0.id == vehicleID && $0.deletedAt == nil }
    }

    /// AI サマリー生成結果を反映してよい現在のセッション・世代であるかを判定します。
    ///
    /// 責務: キャンセル状態・アカウント世代・読込世代・生成世代・表示段階・セッション ID の全一致を保証します。
    private func isCurrentNarrativeSession(
        _ sessionID: ConnectionSessionID,
        accountGeneration expectedAccountGeneration: UInt,
        loadGeneration expectedLoadGeneration: UInt,
        narrativeGeneration expectedNarrativeGeneration: UInt
    ) -> Bool {
        !Task.isCancelled
            && accountGeneration == expectedAccountGeneration
            && loadGeneration == expectedLoadGeneration
            && narrativeGeneration == expectedNarrativeGeneration
            && state.phase == .loaded
            && state.sessionID == sessionID
    }
}
