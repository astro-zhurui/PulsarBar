// Copyright (c) 2026 Rui Zhu. Licensed under the MIT License.

import Foundation

enum ResolvedLanguage: Equatable, Sendable {
    case zhHans
    case english

    var isChinese: Bool {
        self == .zhHans
    }
}

enum AppLanguage: String, Codable, CaseIterable, Sendable {
    case system
    case zhHans = "zh"
    case english = "en"

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? "system"
        switch raw {
        case "zh", "zh-hans", "zh_hans", "zh-cn", "zh_cn", "chinese":
            self = .zhHans
        case "en", "en-us", "en_us", "english":
            self = .english
        default:
            self = .system
        }
    }

    static var isSystemChinese: Bool {
        guard let first = Locale.preferredLanguages.first?.lowercased() else {
            return false
        }
        return first.hasPrefix("zh")
    }

    var resolved: ResolvedLanguage {
        switch self {
        case .zhHans:
            return .zhHans
        case .english:
            return .english
        case .system:
            return Self.isSystemChinese ? .zhHans : .english
        }
    }

    func displayName(in lang: ResolvedLanguage) -> String {
        switch self {
        case .system:
            let detected = Self.isSystemChinese
                ? L10n.text("简体中文", "Chinese", in: lang)
                : "English"
            return L10n.text("跟随系统（\(detected)）", "Follow System (\(detected))", in: lang)
        case .zhHans:
            return "简体中文"
        case .english:
            return "English"
        }
    }
}

/// Lightweight thread-safe bilingual localization helper backed by `PulsarBarConfig.language`.
enum L10n {
    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var currentLanguage: AppLanguage = .system

        func set(_ language: AppLanguage) {
            lock.lock()
            currentLanguage = language
            lock.unlock()
        }

        func get() -> ResolvedLanguage {
            lock.lock()
            let lang = currentLanguage
            lock.unlock()
            return lang.resolved
        }
    }

    private static let state = State()

    static func update(_ language: AppLanguage) {
        state.set(language)
    }

    static var current: ResolvedLanguage {
        state.get()
    }

    static var isChinese: Bool {
        current.isChinese
    }

    static func text(_ zh: String, _ en: String) -> String {
        isChinese ? zh : en
    }

    static func text(_ zh: String, _ en: String, in lang: ResolvedLanguage) -> String {
        lang.isChinese ? zh : en
    }
}
