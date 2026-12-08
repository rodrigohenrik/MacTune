import Foundation
import AppKit

/// Localized string. The English text is the key; Resources/<lang>.lproj/Localizable.strings holds translations.
func L(_ key: String, _ args: CVarArg...) -> String {
    let format = NSLocalizedString(key, comment: "")
    return args.isEmpty ? format : String(format: format, arguments: args)
}

enum AppLanguage: String, CaseIterable, Identifiable {
    case system, en, ptBR = "pt-BR", es
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return L("System default")
        case .en: return "English"
        case .ptBR: return "Português (Brasil)"
        case .es: return "Español"
        }
    }

    static var stored: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? "system") ?? .system
    }

    /// Takes effect on next launch.
    static func apply(_ lang: AppLanguage) {
        let d = UserDefaults.standard
        d.set(lang.rawValue, forKey: "appLanguage")
        if lang == .system { d.removeObject(forKey: "AppleLanguages") } else { d.set([lang.rawValue], forKey: "AppleLanguages") }
        d.synchronize()
    }

    static func relaunch() {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: cfg) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
