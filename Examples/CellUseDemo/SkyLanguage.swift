// Local modification: the UI changes immediately. Each session captures
// the selected reply language at connection time without changing iOS.
import Foundation
import SwiftUI

enum SkyLanguage: String, CaseIterable, Identifiable, Sendable {
    case system, simplifiedChinese = "zh-Hans", english = "en"
    static let key = "skyphone.displayLanguage"
    var id: String { rawValue }

    static func resolved(_ value: String) -> Self { Self(rawValue: value) ?? .system }
    var locale: Locale {
        self == .system ? .autoupdatingCurrent : Locale(identifier:rawValue)
    }
    var isChinese: Bool {
        switch self {
        case .system:
            let preferred = Locale.preferredLanguages.first ?? Locale.autoupdatingCurrent.identifier
            return Locale.Language(identifier:preferred).languageCode?.identifier == "zh"
        case .simplifiedChinese: return true
        case .english: return false
        }
    }
    var title: String {
        switch self {
        case .system: skyText("Follow system", "跟随系统")
        case .simplifiedChinese: "简体中文"
        case .english: "English"
        }
    }
}

var skyChinese: Bool {
    SkyLanguage.resolved(UserDefaults.standard.string(forKey:SkyLanguage.key) ?? "system").isChinese
}

func skyText(_ english: String, _ chinese: String) -> String {
    skyChinese ? chinese : english
}

struct SkyLanguagePicker: View {
    @Binding var selection: String
    var body: some View {
        Picker(selection:$selection) {
            ForEach(SkyLanguage.allCases) { language in
                Text(language.title).tag(language.rawValue)
            }
        } label: {
            HStack(spacing:14) {
                Image(systemName:"globe")
                    .font(.system(size:17, weight:.semibold))
                    .foregroundStyle(.white)
                    .frame(width:34,height:34)
                    .background(Color.blue.gradient, in:RoundedRectangle(cornerRadius:10))
                    .accessibilityHidden(true)
                Text(skyText("Language · 语言", "语言 · Language"))
            }.padding(.vertical,4)
        }.pickerStyle(.menu).accessibilityIdentifier("skyphone.language")
    }
}
