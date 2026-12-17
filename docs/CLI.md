# `droidhud` command reference

`droidhud` is the command-line twin of the Droid HUD app. It runs the same core engine on macOS and Linux, so its counts, states and filters match the HUD.

```sh
droidhud [command] [arguments…] [options]
```

With no command it runs `status`. A first word that isn't a command is treated as a filter, so `droidhud is:running` is `droidhud status is:running`. From a checkout, use `swift run droidhud …`.

## Setup

The CLI needs a Factory API key, except with `--demo` and for `version`, `update` and `help`. It uses the first of:

1. `FACTORY_API_KEY` in the environment.
2. `~/.config/droid-hud/config.json` (or `$XDG_CONFIG_HOME/droid-hud/config.json`):

   ```json
   { "apiKey": "fk-...", "baseURL": "https://api.factory.ai", "webBaseURL": "https://app.factory.ai" }
   ```

   Keep it private: `chmod 600 ~/.config/droid-hud/config.json`.

The macOS app's Keychain key is not read by the CLI. Run `droidhud doctor` to check the key, connectivity and every endpoint the HUD reads.

| Variable | Effect |
| --- | --- |
| `FACTORY_API_KEY` | API key |
| `FACTORY_API_BASE_URL` | API base URL (default `https://api.factory.ai`), for example a proxy or a mock server |
| `XDG_CONFIG_HOME` | Where to look for `droid-hud/config.json` (default `~/.config`) |
| `NO_COLOR` | Turns colors off, like `--no-color` |

## Watch the fleet

| Command | What it shows |
| --- | --- |
| `status [filter…]` | A snapshot: who needs you (with each prompt's gist), then droids grouped under their workstreams, then other sessions. The default command. |
| `top [filter…]` | A full-screen live dashboard. Answer, reply and interrupt from the keyboard. See [below](#droidhud-top). Needs an interactive terminal, except with `--once`, which prints one frame and exits. |
| `watch [filter…]` | A live, auto-refreshing status view with a 10-minute activity sparkline and an event feed (finished, needs you, stalled, budget reached, PR opened…). Ctrl-C quits. |
| `needs` | Droids waiting on you, longest wait first, with the full prompt: the commands a permission prompt wants to run and the options it accepts, or a question and its choices. |
| `workstreams` | Each workstream with its preview and its agents. |
| `show <id>` | One session: status, model, repo and branch, credits, linked PRs, its Factory link and its last 12 messages. |
| `search <query>` | Full-text search across session messages, 20 sessions at most. |
| `digest [hours]` | What happened since midnight, or in the last N hours: finished, waiting, PRs and credits, ready to paste into a stand-up. |
| `prs [filter…]` | Pull requests your droids opened, newest first. |
| `repos` | Droids, running, waiting, idle, PRs and credits per repository. |
| `stats` | Fleet statistics: totals, credits today, top models, repos and spenders, computers and automations. |
| `automations` | Automations with their schedule in words, the next run, the last 10 runs and the last failure. |
| `automation <id>` | One automation: schedule, recent runs, failures and pauses. |
| `computers` | Computers with their provider, status and disk use. |
| `computer <id\|name>` | One computer: status, disk, resources and the last hour of load. |
| `environments` | Environments and their latest builds. |
| `usage` | Plan usage windows (5 hours, week, month) and token analytics. |
| `readiness [repo]` | Agent readiness reports, newest first. |
| `wiki [repo-url]` | Wiki runs with page counts and video overviews. |
| `export [json\|csv\|md]` | The whole snapshot to stdout (JSON by default). |
| `whoami` | The key's principal and org, and API health. |
| `doctor` | Checks the key, connectivity and API access. Exits 1 if a check fails. |
| `open <id>` | Prints the session's Factory link and opens it in the browser. |

## Act on a droid

Each write goes through one documented Factory endpoint; the [write audit](write-audit.md) lists them. If Factory refuses, the CLI says why, prints the session's Factory link and exits 1.

| Command | What it does |
| --- | --- |
| `approve <id> [option]` | Answers the pending permission prompt. The default option is `proceed_once`; `droidhud needs` lists the others a prompt accepts. |
| `deny <id>` | Denies the pending permission prompt, or dismisses a question. |
| `answer <id> <text…>` | Answers a droid's question with an option number or your own text. For several questions, separate the answers with `\|`: `droidhud answer 0004 "1 \| staging"`. |
| `reply <id> <text…>` | Sends a message to the session. |
| `interrupt <id>` | Stops a running droid. |

`<id>` can be any unique prefix of a session id, such as the 8 characters `status` prints.

## Filters

`status`, `top`, `watch` and `prs` take the HUD query language as trailing words:

```sh
droidhud status is:running repo:web -is:idle
droidhud prs repo:droid-hud
droidhud top is:needs model:opus
```

| Term | Matches |
| --- | --- |
| `is:running`, `is:queued`, `is:idle`, `is:needs` (or `is:attention`), `is:archived` | State |
| `is:pinned`, `is:muted` | Sessions you pinned or muted in the app |
| `is:orchestrator`, `is:agent`, `is:workstream`, `is:pr` | Role, or sessions with a linked pull request |
| `repo:`, `model:`, `computer:`, `branch:`, `id:` | That field contains the value |
| `ws:` | Workstream id or title |
| `-term` | Negates any term |
| `"exact phrase"`, other words | Title, repo, branch, model or id, case-insensitive |

## `droidhud top`

A full-screen terminal dashboard, like htop for droids. It needs nothing beyond the binary.

![droidhud top in Factory Dark, on demo data](images/tui-top-dark.png)

Panes: Needs you, Droids (grouped under workstreams, with credit burn sparklines), Workstreams, Activity, Credits, Events, and a strip for the selected droid.

| Key | Action |
| --- | --- |
| `j` / `k`, `Tab` | Move, switch pane |
| `Enter` | Answer the selected prompt, or show details |
| `a` / `d` | Allow once / deny |
| `r`, `i` | Reply, interrupt |
| `n` | Jump to the next droid waiting on you |
| `/`, `s` | Filter with the query language, change the sort |
| `f` | Search every session's messages; open a match's details, or open it in Factory |
| `t`, `z`, `p` | Pick a theme, zoom a pane, pause |
| `o` | Open the session in Factory |
| `?`, `q` | Help, quit |

The mouse works too: click a row to select it, click again to open it, and scroll the pane under the pointer. `--no-mouse` leaves the mouse to the terminal, for example for text selection.

Every write shows what it will send and the endpoint, and waits for `y`; grants broader than one request need a capital `Y`.

## Options

| Option | Applies to | Effect |
| --- | --- | --- |
| `--demo` | all | Use a simulated fleet; no key needed |
| `--json` | `status`, `needs`, `prs`, `repos`, `update`, `usage`, `readiness`, `wiki`, `environments`, `computer`, `automation` | Print JSON instead of a table |
| `--no-color` | all | No ANSI colors (also when stdout isn't a terminal) |
| `--subagents` | all | Include subagent sessions |
| `--limit N` | all | Fetch at most N sessions (default 150) |
| `--interval S` | `watch`, `top` | Refresh every S seconds (default: adaptive, faster while droids run) |
| `--stall M` | `watch`, `top` | Flag running droids quiet for M minutes (default 20, `0` turns it off) |
| `--budget N` | `watch`, `top` | Alert once today's credits reach N |
| `--remind M` | `watch`, `top` | Remind once a droid has waited on you M minutes (default 15, `0` turns it off) |
| `--theme NAME` | `top` | Any app theme id, such as `factory`, `factory-light`, `midnight`, `phosphor`, `tron` or `paper` |
| `--color MODE` | `top` | `truecolor`, `256` or `none` (default: detected from the terminal) |
| `--bell` | `top` | Ring the terminal bell when a droid starts waiting on you |
| `--no-mouse` | `top` | Don't capture the mouse |
| `--once` | `top` | Print one frame and exit; works in pipes and CI (plain text when piped, exit 1 when nothing could load) |
| `--size WxH` | `top --once` | Frame size (default: the terminal's, or 120x40) |
| `-h`, `--help` | | Print usage |

## Versions and updates

```sh
droidhud version            # droidhud 0.1.0
droidhud update             # is there a newer release on GitHub?
droidhud update --pre       # include pre-releases
droidhud update --json
```

`update` calls GitHub's public releases API without credentials and never installs anything. Homebrew users upgrade with `brew upgrade droidhud`.

## Scripting

JSON output uses ISO 8601 dates and sorted keys, so it diffs cleanly:

```sh
# Ids of droids waiting on you
droidhud needs --json | jq -r '.sessions[].id'

# Credits per repository
droidhud repos --json | jq -r '.[] | "\(.name)\t\(.credits)"'
```

Exit codes: `0` success; `1` an API error, an unknown or missing session id, a refused write or a failed `doctor` check; `2` no API key, missing search or reply text, an option the prompt doesn't accept, or `top` without a terminal (except with `--once`).
