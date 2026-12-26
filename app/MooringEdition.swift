/// Which Mooring this is. The App Store version (MOORING_STORE) is the same
/// app in the App Sandbox, with only public APIs: Mac to Mac, updated by the
/// App Store. The download also opens Linux desktops through the Mac's own
/// ssh, which a sandboxed app cannot give its keys. See docs/APP-STORE.md.
enum MooringEdition {
#if MOORING_STORE
    static let isAppStore = true
#else
    static let isAppStore = false
#endif
    /// A display sized for the viewer needs the private virtual display API on
    /// the sharing Mac.
    static let offersMatchedDisplay = !isAppStore
}
