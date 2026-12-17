# Droid HUD landing page

Plain HTML, CSS and a little JavaScript; no build step or dependencies. The mockup images and hero
come from `design/mockups/` and `docs/images/`, copied in by `scripts/build-site.sh` so they aren't
stored twice.

```sh
scripts/build-site.sh                       # → dist/site
python3 -m http.server -d dist/site 8000    # preview at http://localhost:8000
```

`.github/workflows/pages.yml` publishes it to GitHub Pages on every push to main that touches the
site. Turn Pages on once under Settings → Pages → Source: GitHub Actions, then set the repository
variable `PAGES_ENABLED` to `true` (Settings → Secrets and variables → Actions → Variables). Until
then the workflow only builds the site.

The terminal samples in `index.html` are real `droidhud --demo status` and `droidhud --demo needs`
output, converted from ANSI colors to spans.
