#if os(macOS)
import SwiftUI
import ZD8Domain

/// 整備記録の見出しを、手入力の表題または部品・作業の型・残りの件数から1行にします。
struct MacOSMaintenanceRecordHeadlineText: View {
    /// 見出しを作る記録です。
    let record: MaintenanceRecord
    /// 部品の表示名キーを引くカタログです。
    let catalog: MaintenanceCatalog

    /// 見出しの要素を1行の文言へ並べます。
    ///
    /// 責務: `MaintenanceRecordHeadline` の要素をローカライズ済みのテキストへ組み立てます。
    var body: some View {
        let parts = MaintenanceRecordHeadline.make(record: record, catalog: catalog)
        if let customTitle = parts.customTitle {
            Text(customTitle)
        } else if parts.damageKindLocalizationKey != nil || !parts.damageLocationLocalizationKeys.isEmpty {
            Text(damageTitle(parts))
        } else {
            composed(parts)
        }
    }

    /// 傷の種類と場所を空白でつないだ見出しです。
    ///
    /// 責務: 種類の名前と、場所の名前の列(言語に合わせた区切り)を連結します。
    /// - Parameter parts: 見出しの要素。
    /// - Returns: 連結した文字列。
    private func damageTitle(_ parts: MaintenanceRecordHeadline) -> String {
        let kind = parts.damageKindLocalizationKey.map { String(localized: String.LocalizationValue($0)) }
        let locations = ListFormatter.localizedString(
            byJoining: parts.damageLocationLocalizationKeys.map { String(localized: String.LocalizationValue($0)) }
        )
        return [kind, locations.isEmpty ? nil : locations].compactMap { $0 }.joined(separator: " ")
    }

    /// 部品、作業の型、残りの件数を空白でつないだテキストです。
    ///
    /// 責務: 自動の見出しの要素を順に連結します。
    /// - Parameter parts: 見出しの要素。
    /// - Returns: 連結したテキスト。
    private func composed(_ parts: MaintenanceRecordHeadline) -> Text {
        var words: [String] = []
        if let key = parts.partLocalizationKey {
            words.append(String(localized: String.LocalizationValue(key)))
        } else if let name = parts.customPartName {
            words.append(name)
        }
        if let key = parts.workTypeLocalizationKey {
            words.append(String(localized: String.LocalizationValue(key)))
        }
        if parts.additionalItemCount > 0 {
            words.append(String(format: String(localized: "maintenance.headline.more"), parts.additionalItemCount))
        }
        return Text(words.joined(separator: " "))
    }
}
#endif
