import Foundation
import ZD8Domain

extension UnavailableConnectionSessionRepository {
    /// 車両ID一覧の取得を利用不能として失敗させます。
    ///
    /// 責務: 1件の車両ID収集要求を明示的な保存先利用不能へ変換します。
    /// - Parameter accountIdentifier: 取得できないAppleアカウント識別子。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func vehicleIDs(for accountIdentifier: String) throws -> [VehicleID] {
        throw ConnectionSessionRepositoryError.unavailable
    }
}
