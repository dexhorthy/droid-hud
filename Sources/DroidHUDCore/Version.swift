/// The version this build of Droid HUD reports. The release workflow stamps it from the git tag
/// (`scripts/set-version.sh`), so a tagged build always matches its GitHub release.
public enum DroidHUDVersion {
    public static let current = "0.1.0"
    /// GitHub `owner/name` that publishes releases.
    public static let repository = "dexhorthy/droid-hud"
}
