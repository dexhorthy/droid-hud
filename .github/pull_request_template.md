## What changed

<!-- One or two sentences. Link the issue if there is one. -->

## How I tested it

<!-- swift test, droidhud --demo, scripts/mac-check.sh, screenshots for UI changes. -->

## Checklist

- [ ] `swift build` and `swift test` pass
- [ ] Logic that doesn't need AppKit or SwiftUI is in `DroidHUDCore`, with tests
- [ ] New API calls use documented Factory endpoints; refused writes fall back to opening Factory
- [ ] No credentials, real session content or personal data in code, fixtures or screenshots
- [ ] FEATURES.md status and CHANGELOG.md `Unreleased` updated for user-visible changes
- [ ] Scripts and workflows pass `shellcheck` and `actionlint`
