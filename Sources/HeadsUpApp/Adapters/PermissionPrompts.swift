import HeadsUpCore

/// The adapters that may make macOS show a permission prompt window (Calendar, Reminders,
/// Automation) report it here, around the request call. HUDStore decides what the HUD does
/// meanwhile (`permissionPromptBegan()`).
@MainActor
final class PermissionPrompts {
    /// Set once the HUD exists; the adapters are made before it.
    weak var hud: HUDStore?

    func begin() { hud?.permissionPromptBegan() }
    func end() { hud?.permissionPromptEnded() }
}
