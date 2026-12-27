#if os(macOS)
import SwiftUI
import ZD8Domain

/// 整備記録の見出しを、手入力の表題または部品・作業の型・残りの件数から1行にします。
struct MacOSMaintenanceRecordHeadlineText: View {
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
            Text(Self.composedText(parts, locale: locale))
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

    /// 部品、作業の型、残りの件数を空白でつないだ文字列です。
    ///
    /// 責務: 自動の見出しの要素を指定ロケールの言語と書式で順に連結します。
    /// - Parameters:
    ///   - parts: 見出しの要素。
    ///   - locale: 文言の解決と数値書式に使うロケール。
    /// - Returns: 連結した文字列。
    nonisolated static func composedText(_ parts: MaintenanceRecordHeadline, locale: Locale) -> String {
        var words: [String] = []
        if let key = parts.partLocalizationKey {
            words.append(String(localized: LocalizedStringResource(String.LocalizationValue(key), locale: locale)))
        } else if let name = parts.customPartName {
            words.append(name)
        }
        if let key = parts.workTypeLocalizationKey {
            words.append(String(localized: LocalizedStringResource(String.LocalizationValue(key), locale: locale)))
        }
        if parts.additionalItemCount > 0 {
            let format = String(localized: LocalizedStringResource("maintenance.headline.more", locale: locale))
            words.append(String(format: format, locale: locale, parts.additionalItemCount))
        }
        return words.joined(separator: " ")
    }
}
#endif
