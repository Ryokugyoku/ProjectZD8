#if os(iOS)
import SwiftUI
import ZD8Domain

/// 整備記録の見出しを、手入力の表題または部品・作業の型・残りの件数から1行にします。
struct IOSMaintenanceRecordHeadlineText: View {
    /// 見出しを作る記録です。
    let record: MaintenanceRecord
    /// 部品の表示名キーを引くカタログです。
    let catalog: MaintenanceCatalog
    /// 表示言語と書式に追従するための環境ロケールです。
    @Environment(\.locale) private var locale

    /// 見出しの要素を1行の文言へ並べます。
    ///
    /// 責務: `MaintenanceRecordHeadline` の要素をローカライズ済みのテキストへ組み立てます。
    var body: some View {
        let parts = MaintenanceRecordHeadline.make(record: record, catalog: catalog)
        if let customTitle = parts.customTitle {
            Text(customTitle)
        } else if parts.damageKindLocalizationKey != nil || !parts.damageLocationLocalizationKeys.isEmpty {
            Text(Self.damageTitle(parts, locale: locale))
        } else {
            composed(parts)
        }
    }

    /// 傷の種類と場所を空白でつないだ見出しです。
    ///
    /// 責務: 種類の名前と、場所の名前の列(指定ロケールの言語に合わせた区切り)を連結します。
    /// - Parameters:
    ///   - parts: 見出しの要素。
    ///   - locale: 文言の解決とリスト区切りに使うロケール。
    /// - Returns: 連結した文字列。
    nonisolated static func damageTitle(_ parts: MaintenanceRecordHeadline, locale: Locale) -> String {
        let kind = parts.damageKindLocalizationKey.map {
            String(localized: LocalizedStringResource(String.LocalizationValue($0), locale: locale))
        }
        let localizedLocations = parts.damageLocationLocalizationKeys.map {
            String(localized: LocalizedStringResource(String.LocalizationValue($0), locale: locale))
        }
        let locations: String?
        if localizedLocations.isEmpty {
            locations = nil
        } else {
            let formatter = ListFormatter()
            formatter.locale = locale
            let joined = formatter.string(from: localizedLocations) ?? ""
            locations = joined.isEmpty ? nil : joined
        }
        return [kind, locations].compactMap { $0 }.joined(separator: " ")
    }

    /// 残りの明細件数を示す文言を返します。
    ///
    /// 責務: 追加件数のローカライズ文言を指定ロケールの言語・数値書式で組み立てます。
    /// - Parameters:
    ///   - count: 追加明細の件数。
    ///   - locale: 文言の解決と数値書式に使うロケール。
    /// - Returns: 整形された追加件数文字列。
    nonisolated static func additionalItemsText(count: Int, locale: Locale) -> String {
        let format = String(localized: LocalizedStringResource("maintenance.headline.more", locale: locale))
        return String(format: format, locale: locale, count)
    }

    /// 部品、作業の型、残りの件数を空白でつないだテキストです。
    ///
    /// 責務: 自動の見出しの要素を順に連結します。
    /// - Parameter parts: 見出しの要素。
    /// - Returns: 連結したテキスト。
    private func composed(_ parts: MaintenanceRecordHeadline) -> Text {
        var text = Text("")
        if let key = parts.partLocalizationKey {
            text = text + Text(LocalizedStringKey(key))
        } else if let name = parts.customPartName {
            text = text + Text(name)
        }
        if let key = parts.workTypeLocalizationKey {
            text = text + Text(" ") + Text(LocalizedStringKey(key))
        }
        if parts.additionalItemCount > 0 {
            text = text + Text(" ") + Text(Self.additionalItemsText(count: parts.additionalItemCount, locale: locale))
        }
        return text
    }
}
#endif
