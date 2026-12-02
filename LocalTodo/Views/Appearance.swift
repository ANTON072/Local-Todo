import SwiftUI

/// ウィンドウ全体の外観（GLOSSARY.md の「外観」）。表示メニューで選び、次の起動で戻る。
enum Appearance: Hashable, CaseIterable {
    case system
    case light
    case dark

    /// 外観を `@AppStorage` で保つキー。
    static let storageKey = "appearance"

    /// `@AppStorage` に保存する文字列。変えると保存した外観が外れる。
    var storedValue: String {
        switch self {
        case .system: "system"
        case .light: "light"
        case .dark: "dark"
        }
    }

    /// 起動時に保存値から戻す。空や未知の値（初回起動など）はシステムにする。
    init(storedValue: String) {
        self = Self.allCases.first { $0.storedValue == storedValue } ?? .system
    }

    var title: String {
        switch self {
        case .system: "システム"
        case .light: "ライト"
        case .dark: "ダーク"
        }
    }

    /// `preferredColorScheme` に渡す値。システムは nil で、Mac の設定に従う。
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
