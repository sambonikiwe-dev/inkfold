import Foundation

/// Where the Library menu's Privacy policy and Contact support go. Both are set in
/// Config/Signing.xcconfig, and one that isn't set stays out of the menu.
struct AppLinks {
    static let sampleArgument = "-InkfoldSampleLinks"
    static let current = make()

    let privacyPolicy: URL?
    let supportEmail: String?

    var isEmpty: Bool { privacyPolicy == nil && supportEmail == nil }

    var supportMail: URL? {
        supportEmail.flatMap { URL(string: "mailto:\($0)?subject=Inkfold%20support") }
    }

    /// `privacyPage` has no https:// in front, because a settings file reads // as a comment.
    init(privacyPage: String?, supportEmail: String?) {
        let page = privacyPage?.trimmingCharacters(in: .whitespaces) ?? ""
        let email = supportEmail?.trimmingCharacters(in: .whitespaces) ?? ""
        let isPage = page.range(of: #"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+(/[A-Za-z0-9._/-]*)?$"#, options: .regularExpression) != nil
        let isEmail = email.range(of: #"^[A-Za-z0-9._+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$"#, options: .regularExpression) != nil
        privacyPolicy = isPage ? URL(string: "https://\(page)") : nil
        self.supportEmail = isEmail ? email : nil
    }

    private static func make() -> AppLinks {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains(sampleArgument) {
            return AppLinks(privacyPage: "example.com/privacy", supportEmail: "support@example.com")
        }
        #endif
        return AppLinks(
            privacyPage: Bundle.main.object(forInfoDictionaryKey: "InkfoldPrivacyPage") as? String,
            supportEmail: Bundle.main.object(forInfoDictionaryKey: "InkfoldSupportEmail") as? String
        )
    }
}
