import Foundation

/// 版本号唯一真相源。
/// 改版本只改这里一行，build.sh 会把它写进 Info.plist，界面也读它。
/// 规则：小修复改第三位（1.0.1），较大更新改第二位（1.1），大改改第一位（2.0）。
enum AppVersion {
    static let current = "1.5.2"
    static let build = "10"

    static var display: String { "v\(current)" }
}
