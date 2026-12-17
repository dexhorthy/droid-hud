# Homebrew packaging

Templates for a Homebrew tap. Each tagged release renders them with real checksums
(`scripts/render-homebrew.sh`) and attaches the results to the GitHub release as
`droid-hud.rb` (the app, a cask) and `droidhud.rb` (the CLI, a formula).

## Publishing a tap

1. Create a public repo named `dexhorthy/homebrew-tap`.
2. For each release, download `droid-hud.rb` and `droidhud.rb` from the release and commit them as
   `Casks/droid-hud.rb` and `Formula/droidhud.rb`.
3. Users install with:

   ```sh
   brew install --cask dexhorthy/tap/droid-hud   # the menu bar app
   brew install dexhorthy/tap/droidhud           # the CLI (macOS and Linux x86_64)
   ```

To check a rendered file locally: `brew audit --new --cask ./droid-hud.rb` and
`brew install --build-from-source ./droidhud.rb && brew test droidhud`.

The app is ad-hoc signed unless the release workflow has Developer ID secrets (see
`docs/RELEASING.md`). Without notarization, macOS asks for confirmation on first launch; the cask's
caveats explain how.
