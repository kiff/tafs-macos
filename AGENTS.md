# AGENTS.md

For AI assistants working on tafs for Mac. Read this first; the rest is in [docs/](docs/).

## Before removing or renaming code

Before deleting, renaming or changing a function's signature, run
`DO_NOT_TRACK=1 trail callers <symbol>` and `trail blast`, and name what you checked in the pull request.
The code map (`.trail/`) is local only: nothing it generates is committed.
