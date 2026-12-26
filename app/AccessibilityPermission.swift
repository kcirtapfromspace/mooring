import ApplicationServices

/// Accessibility lets Mooring send ⌘-Tab and other system shortcuts to a
/// paired Mac while viewing it. Mooring only asks; the person decides in
/// System Settings → Privacy & Security → Accessibility.
enum AccessibilityPermission {
#if MOORING_STORE
    // A sandboxed app can be allowed to send input events, but not to use the
    // rest of Accessibility. macOS lists both in the same place.
    static var isTrusted: Bool { CGPreflightPostEventAccess() }
    static func request() { _ = CGRequestPostEventAccess() }
#else
    static var isTrusted: Bool { AXIsProcessTrusted() }
    static func request() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
#endif
}
