import Foundation
import Security

/// How a binary is signed, which decides whether macOS keeps its Accessibility
/// permission when the binary is replaced. TCC remembers ad-hoc signed binaries by
/// their exact hash, but certificate-signed ones by identifier + certificate.
enum CodeSignature {
    case missing
    case unsigned
    case adHoc
    case certificate(String)

    static func of(path: String) -> CodeSignature {
        guard FileManager.default.fileExists(atPath: path) else { return .missing }
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &staticCode) == errSecSuccess,
              let staticCode
        else { return .unsigned }

        var information: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(staticCode, flags, &information) == errSecSuccess,
              let info = information as? [String: Any]
        else { return .unsigned }

        if let certificates = info[kSecCodeInfoCertificates as String] as? [SecCertificate],
           let leaf = certificates.first {
            let name = SecCertificateCopySubjectSummary(leaf) as String? ?? "unknown certificate"
            return .certificate(name)
        }
        if info[kSecCodeInfoIdentifier as String] != nil {
            return .adHoc
        }
        return .unsigned
    }

    var keepsPermissionAcrossRebuilds: Bool {
        if case .certificate = self { return true }
        return false
    }

    var summary: String {
        switch self {
        case .missing: "binary not found"
        case .unsigned: "unsigned"
        case .adHoc: "ad-hoc (Accessibility permission resets on every rebuild)"
        case let .certificate(name): name
        }
    }
}
