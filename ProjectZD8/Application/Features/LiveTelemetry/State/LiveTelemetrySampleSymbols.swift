import ZD8Domain
/// リアルタイム表示のPIDと分類に対応するSF Symbol名を返す名前空間です。
///
/// iOSとmacOSで共通の対応表です。
enum LiveTelemetrySampleSymbols {
    /// 主要 KPI の PID 要求に対応する SF Symbol 名の対応表です。
    private static let primarySymbolMap: [OBDPIDRequest: String] = [
        OBDPIDRequest(service: 0x01, pid: 0x0C): "gauge.with.dots.needle.67percent",
        OBDPIDRequest(service: 0x01, pid: 0x0D): "road.lanes",
        OBDPIDRequest(service: 0x01, pid: 0x05): "thermometer.medium",
        OBDPIDRequest(service: 0x01, pid: 0x5C): "oilcan.fill",
        OBDPIDRequest(service: 0x01, pid: 0x11): "slider.horizontal.3",
        OBDPIDRequest(service: 0x01, pid: 0x42): "battery.100percent",
    ]

    /// 主要値カードのシンボルを返します。
    ///
    /// 責務: 1件のPID要求を主要KPI（回転数・車速・水温・油温・スロットル開度・バッテリー電圧）または汎用のSF Symbol名へ変換します。
    /// - Parameter request: シンボルを選ぶPID要求。
    /// - Returns: 対応する標準 SF Symbol 名。該当しない場合は `waveform.path.ecg`。
    static func primarySymbol(for request: OBDPIDRequest) -> String {
        primarySymbolMap[request] ?? "waveform.path.ecg"
    }

    /// 分類のシンボルを返します。
    ///
    /// 責務: 1件のPID分類を分類カード・分類選択用のSF Symbol名へ変換します。
    /// - Parameter category: シンボルを選ぶPID分類。
    /// - Returns: 分類の意味を補助するSF Symbol名。
    static func categorySymbol(for category: OBDPIDCategory) -> String {
        switch category {
        case .engine: "engine.combustion"
        case .thermalManagement: "thermometer.medium"
        case .drivetrain: "gearshape.2"
        case .drivingBehavior: "road.lanes"
        case .electrical: "bolt.car"
        }
    }
}
