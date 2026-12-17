# Security

## Reporting a vulnerability

Please report security issues privately through
[GitHub's private vulnerability reporting](https://github.com/dexhorthy/droid-hud/security/advisories/new),
not in a public issue. Include what you found, how to reproduce it and what an attacker could do.
You'll get a reply within a few days.

## How Droid HUD handles your key and your data

- **Where the key lives.** The app stores your Factory API key in the macOS Keychain (service
  `com.dexhorthy.droidhud.api-key`). It also reads `FACTORY_API_KEY` and
  `~/.config/droid-hud/config.json`; keep that file `chmod 600`. Keys are masked everywhere they're shown.
- **Where it goes.** The key is sent only to the Factory API base URL of the active profile
  (default `https://api.factory.ai`), over HTTPS. App Transport Security blocks plain HTTP.
- **What it changes.** Droid HUD reads by default. It writes only when you act: answering a prompt,
  sending a message or interrupting a droid, each through a documented endpoint. A `droidhud://reply`
  link never sends on its own; the app asks you first, because any web page can open such a link.
- **Update checks.** The app and `droidhud update` call GitHub's public releases API without
  credentials and send nothing about your droids. Updates are never installed automatically.
- **No telemetry.** Droid HUD has no analytics and no server of its own.
- **Release integrity.** Every release lists SHA-256 checksums in `SHA256SUMS.txt`. Builds are made by
  GitHub Actions from the tagged commit (`.github/workflows/release.yml`).
