import Foundation

/// 起動時の読み込みの結果のうち、ユーザーに知らせるもの（`file`・`noFile` は正常なので知らせない）。
enum LoadAlert: Equatable {
    /// todos.json を読めず、バックアップから起動した。
    case backup
    /// todos.json もバックアップも読めず、0件で起動した。
    case unreadable

    init?(loadSource: Persistence.LoadSource) {
        switch loadSource {
        case .file, .noFile: return nil
        case .backup: self = .backup
        case .unreadable: self = .unreadable
        }
    }

    var title: String {
        switch self {
        case .backup: "前回のデータを読み込めませんでした"
        case .unreadable: "データを読み込めませんでした"
        }
    }

    /// 読めなかったファイルの退避は失敗することもあるので、ファイル名は断定せず、フォルダに残してあるとだけ書く。
    func message(path: String) -> String {
        switch self {
        case .backup:
            """
            todos.json を読み込めなかったため、バックアップ（todos.backup.json）から起動しました。\
            バックアップは前回の起動時点の状態なので、直近の変更は含まれていないことがあります。\
            読めなかったファイルは、次のフォルダに残してあります。
            \(path)
            """
        case .unreadable:
            """
            todos.json もバックアップも読み込めなかったため、Todo が0件の状態で起動しました。\
            読めなかったファイルは、次のフォルダに残してあります。
            \(path)
            """
        }
    }
}

/// 保存の失敗を、続く間は1回だけ知らせるための記録。
/// 失敗でアラートを出し、保存が1回成功したら、次の失敗でまた出す。
struct SaveAlertTracker {
    private var hasAlerted = false

    /// 失敗を記録し、アラートを出すべきなら true を返す。
    mutating func saveFailed() -> Bool {
        defer { hasAlerted = true }
        return !hasAlerted
    }

    /// 保存の成功を記録する。次の失敗でまたアラートを出す。
    mutating func saveSucceeded() {
        hasAlerted = false
    }
}
