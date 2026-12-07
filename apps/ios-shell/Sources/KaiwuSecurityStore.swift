// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import Foundation
import LocalAuthentication
import Security

/// 生物识别（Face ID / Touch ID）与系统 Keychain 加密存储统一封装。
final class KaiwuSecurityStore {
    static let shared = KaiwuSecurityStore()

    private static let serviceName = "com.wujilabs.kaiwu.secureStore"
    private static let errorDomain = "com.wujilabs.kaiwu.security"

    private init() {}

    // MARK: - Biometric Authentication

    func authenticate(
        reason: String,
        allowDevicePasscode: Bool = true,
        fallbackTitle: String? = nil,
        completion: @escaping ([String: Any]) -> Void
    ) {
        let context = LAContext()
        if let fallbackTitle {
            context.localizedFallbackTitle = fallbackTitle
        }

        let policy: LAPolicy = allowDevicePasscode
            ? .deviceOwnerAuthentication
            : .deviceOwnerAuthenticationWithBiometrics

        var evalError: NSError?
        let canEvaluate = context.canEvaluatePolicy(policy, error: &evalError)
        let biometryName = Self.biometryTypeString(context.biometryType)

        guard canEvaluate else {
            let nsErr = evalError
            DispatchQueue.main.async {
                completion([
                    "authenticated": false,
                    "available": false,
                    "biometryType": biometryName,
                    "errorCode": Self.mapLAErrorCode(nsErr),
                    "errorMessage": nsErr?.localizedDescription ?? "当前设备不支持或未启用生物识别",
                ])
            }
            return
        }

        let localizedReason = reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "请验证身份以继续在无极开物中的安全操作"
            : reason

        context.evaluatePolicy(policy, localizedReason: localizedReason) { success, error in
            let nsErr = error as NSError?
            DispatchQueue.main.async {
                if success {
                    completion([
                        "authenticated": true,
                        "available": true,
                        "biometryType": biometryName,
                    ])
                } else {
                    completion([
                        "authenticated": false,
                        "available": true,
                        "biometryType": biometryName,
                        "errorCode": Self.mapLAErrorCode(nsErr),
                        "errorMessage": nsErr?.localizedDescription ?? "身份验证未通过",
                    ])
                }
            }
        }
    }

    private static func biometryTypeString(_ type: LABiometryType) -> String {
        switch type {
        case .faceID:
            return "faceID"
        case .touchID:
            return "touchID"
        case .none:
            return "none"
        default:
            if #available(iOS 17.0, *), type == .opticID {
                return "opticID"
            }
            return "unknown"
        }
    }

    private static func mapLAErrorCode(_ error: NSError?) -> String {
        guard let error else { return "UNKNOWN" }
        guard error.domain == LAError.errorDomain, let code = LAError.Code(rawValue: error.code) else {
            return "ERROR_\(error.code)"
        }
        switch code {
        case .authenticationFailed: return "AUTHENTICATION_FAILED"
        case .userCancel: return "USER_CANCEL"
        case .userFallback: return "USER_FALLBACK"
        case .systemCancel: return "SYSTEM_CANCEL"
        case .passcodeNotSet: return "PASSCODE_NOT_SET"
        case .biometryNotAvailable: return "BIOMETRY_NOT_AVAILABLE"
        case .biometryNotEnrolled: return "BIOMETRY_NOT_ENROLLED"
        case .biometryLockout: return "BIOMETRY_LOCKOUT"
        case .appCancel: return "APP_CANCEL"
        case .invalidContext: return "INVALID_CONTEXT"
        case .notInteractive: return "NOT_INTERACTIVE"
        @unknown default: return "UNKNOWN"
        }
    }

    // MARK: - Keychain Secure Store

    func set(key: String, value: String, requireBiometric: Bool = false) throws {
        let normalizedKey = try validateKey(key)
        guard let valueData = value.data(using: .utf8) else {
            throw makeError(code: -1, message: "待存储内容无法编码为 UTF-8")
        }

        // 先清除旧值，保证访问策略变更（普通 <-> 生物识别）不会触发 errSecDuplicateItem 或属性冲突。
        _ = try? delete(key: normalizedKey)

        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.serviceName,
            kSecAttrAccount as String: normalizedKey,
            kSecValueData as String: valueData,
        ]

        if requireBiometric {
            var accessError: Unmanaged<CFError>?
            guard let accessControl = SecAccessControlCreateWithFlags(
                kCFAllocatorDefault,
                kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
                .biometryCurrentSet,
                &accessError
            ) else {
                let message = (accessError?.takeRetainedValue() as Error?)?.localizedDescription
                    ?? "无法创建生物识别访问控制策略"
                throw makeError(code: Int(errSecAuthFailed), message: message)
            }
            query[kSecAttrAccessControl as String] = accessControl
        } else {
            query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        }

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw makeKeychainError(status: status, operation: "写入安全存储")
        }
    }

    func get(key: String, prompt: String? = nil) throws -> String? {
        let normalizedKey = try validateKey(key)

        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.serviceName,
            kSecAttrAccount as String: normalizedKey,
            kSecReturnData as String: kCFBooleanTrue as Any,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        if let prompt, !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let context = LAContext()
            context.localizedReason = prompt
            query[kSecUseAuthenticationContext as String] = context
        }

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw makeKeychainError(status: status, operation: "读取安全存储")
        }
        guard let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
            throw makeError(code: Int(errSecDecode), message: "安全存储数据解码失败")
        }
        return value
    }

    @discardableResult
    func delete(key: String) throws -> Bool {
        let normalizedKey = try validateKey(key)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.serviceName,
            kSecAttrAccount as String: normalizedKey,
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status == errSecSuccess {
            return true
        }
        if status == errSecItemNotFound {
            return false
        }
        throw makeKeychainError(status: status, operation: "删除安全存储")
    }

    private func validateKey(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 256 else {
            throw makeError(code: Int(errSecParam), message: "安全存储键名不能为空且长度不得超过 256 字符")
        }
        return trimmed
    }

    private func makeKeychainError(status: OSStatus, operation: String) -> NSError {
        let secMsg = (SecCopyErrorMessageString(status, nil) as String?) ?? "OSStatus(\(status))"
        return makeError(code: Int(status), message: "\(operation)失败：\(secMsg)")
    }

    private func makeError(code: Int, message: String) -> NSError {
        NSError(domain: Self.errorDomain, code: code, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
