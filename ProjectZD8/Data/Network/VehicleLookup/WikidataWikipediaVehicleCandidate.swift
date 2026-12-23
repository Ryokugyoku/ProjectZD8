import Foundation

/// Wikidata または Wikipedia から取得した車両候補と出典 URL を表す DTO です。
nonisolated struct WikidataWikipediaVehicleCandidate: Sendable, Equatable {
    /// 候補の取得元サービス種別。
    nonisolated enum Source: String, Sendable, Equatable {
        /// Wikidata エンティティ検索。
        case wikidata
        /// Wikipedia 記事検索。
        case wikipedia
    }

    /// 取得元サービス。
    let source: Source
    /// サービス内識別子（Wikidata の QID または Wikipedia の pageid）。
    let identifier: String
    /// 候補タイトルまたはラベル。
    let title: String
    /// 概要文または検索スニペット（任意）。
    let summary: String?
    /// 検証済みの HTTPS 出典 URL。
    let sourceURL: URL
}
