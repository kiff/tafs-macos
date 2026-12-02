# AGENTS.md

For AI assistants working on tafs for Mac. Read this first; the rest is in [docs/](docs/).

## Before removing or renaming code

Before deleting, renaming or changing a function's signature, run
`DO_NOT_TRACK=1 TRAIL_CLOUD=0 trail callers <symbol>` and `DO_NOT_TRACK=1 TRAIL_CLOUD=0 trail blast`,
and name what you checked in the pull request.

The code map is local only, and nothing it generates is committed (`.trail/` is ignored):
- Install exactly `npm i -g --ignore-scripts @trailhq/trail-code@0.30.5`, never `@nanonets/graft`.
- Every run has `DO_NOT_TRACK=1` and `TRAIL_CLOUD=0` set, so no telemetry, update check or cloud link.
- Build the map with `trail build`, never `trail init`, which writes settings and instruction files into the repo.
- Never use `--deep`, `share`, `init --connect` or `init --team`: `--deep` sends code out, and `--team` commits the map.
- Don't set `OPENROUTER_API_KEY` or `ORCAROUTER_API_KEY` where it runs.
- Don't run it in a folder whose `.env` holds secrets: it reads `.env` from where it runs.
- `trail build` writes `graft/`, `.ignore` and a `.gitignore` line: check `git status` and commit none of them.
