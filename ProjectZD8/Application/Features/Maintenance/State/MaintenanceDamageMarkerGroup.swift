import Foundation
import ZD8Domain

/// 車の図に出す未修理の傷の印を、同じ場所ごとにまとめたグループです。
nonisolated struct MaintenanceDamageMarkerGroup: Identifiable, Equatable, Sendable {
    /// グループが示す場所です。
    let location: MaintenanceDamageLocation
    /// この場所にある未修理の印の一覧です。入力順（新着順）を保持します。
    let markers: [MaintenanceDamageMarker]

    /// 場所を識別子として返します。
    var id: MaintenanceDamageLocation { location }

    /// この場所に複数の印があるかどうかを返します。
    var isMultiple: Bool { markers.count > 1 }

    /// 未修理の印を場所ごとに集約して返します。
    ///
    /// 責務: 初出の場所順および各場所内での入力順（新着順）を保ったままグループ配列を構築します。
    /// - Parameter markers: 集約対象の未修理マーカー配列。
    /// - Returns: 場所ごとにまとめられたグループ配列。
    static func grouped(from markers: [MaintenanceDamageMarker]) -> [MaintenanceDamageMarkerGroup] {
        var order: [MaintenanceDamageLocation] = []
        var buckets: [MaintenanceDamageLocation: [MaintenanceDamageMarker]] = [:]
        for marker in markers {
            if buckets[marker.location] == nil {
                order.append(marker.location)
            }
            buckets[marker.location, default: []].append(marker)
        }
        return order.compactMap { location in
            guard let groupedMarkers = buckets[location] else { return nil }
            return MaintenanceDamageMarkerGroup(location: location, markers: groupedMarkers)
        }
    }

    /// 重複選択メニューに表示する 1 件分の項目タイトルを返します。
    ///
    /// 責務: 傷の種類と発見日を、指定ロケールの言語と書式に従って整形します。
    /// - Parameters:
    ///   - marker: 表示対象のマーカー。
    ///   - locale: 文言解決および日付書式に使うロケール。
    /// - Returns: メニュー項目用のローカライズ済み文字列。
    static func menuItemTitle(for marker: MaintenanceDamageMarker, locale: Locale) -> String {
        let kindKey = marker.kind?.localizationKey ?? "maintenance.damage.marker.kind_unknown"
        let kindText = String(localized: LocalizedStringResource(String.LocalizationValue(kindKey), locale: locale))
        let dateText = marker.discoveredAt.formatted(.dateTime.year().month().day().locale(locale))
        let format = String(localized: LocalizedStringResource("maintenance.damage.marker.menu_item", locale: locale))
        return String(format: format, locale: locale, kindText, dateText)
    }

    /// グループのアクセシビリティラベルを返します。
    ///
    /// 責務: 単一印では場所名のみ、複数印では場所名と未修理件数を指定ロケールで結合します。
    /// - Parameters:
    ///   - group: ラベルを生成するマーカーグループ。
    ///   - locale: 文言解決および数値書式に使うロケール。
    /// - Returns: アクセシビリティ読み上げ用文字列。
    static func accessibilityLabel(for group: MaintenanceDamageMarkerGroup, locale: Locale) -> String {
        let locationText = String(
            localized: LocalizedStringResource(String.LocalizationValue(group.location.localizationKey), locale: locale)
        )
        guard group.markers.count > 1 else { return locationText }
        let format = String(
            localized: LocalizedStringResource("maintenance.damage.marker.group_accessibility", locale: locale)
        )
        return String(format: format, locale: locale, locationText, group.markers.count)
    }
}
