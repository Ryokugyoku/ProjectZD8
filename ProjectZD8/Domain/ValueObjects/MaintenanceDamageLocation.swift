import Foundation

/// 傷・損傷の場所を示す、車の上面図の領域です。
nonisolated public enum MaintenanceDamageLocation: String, Codable, CaseIterable, Sendable {
    /// フロントバンパーです。
    case frontBumper = "front_bumper"
    /// ボンネットです。
    case hood = "hood"
    /// ルーフです。
    case roof = "roof"
    /// トランクです。
    case trunk = "trunk"
    /// リアバンパーです。
    case rearBumper = "rear_bumper"
    /// 左前フェンダーです。
    case leftFrontFender = "left_front_fender"
    /// 左前ドアです。
    case leftFrontDoor = "left_front_door"
    /// 左後ドアです。
    case leftRearDoor = "left_rear_door"
    /// 左後フェンダーです。
    case leftRearFender = "left_rear_fender"
    /// 右前フェンダーです。
    case rightFrontFender = "right_front_fender"
    /// 右前ドアです。
    case rightFrontDoor = "right_front_door"
    /// 右後ドアです。
    case rightRearDoor = "right_rear_door"
    /// 右後フェンダーです。
    case rightRearFender = "right_rear_fender"
    /// 左ミラーです。
    case leftMirror = "left_mirror"
    /// 右ミラーです。
    case rightMirror = "right_mirror"
    /// フロントガラスです。
    case windshield = "windshield"
    /// リアガラスです。
    case rearWindow = "rear_window"
    /// ホイールです。
    case wheels = "wheels"
}
