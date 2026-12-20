# raddr

R package. Reports what an IP address literal means under each standard and implementation that disagrees about it, and classifies parsed values against the IANA special-purpose registries. Pure R, offline.

- Shower, not protector: output is facts and reason codes, never an allow/deny verdict or a risk score.
- Dialect: one reading of a literal (`strict`, `whatwg`, `pton`, `aton`), not a locale.

## Issues

- Tracker: [raddr GitLab Issues](https://gitlab.com/bart-turczynski/raddr/-/work_items); cross-repository work: seor's backlog.
- Before filing: search open issues for a duplicate. Before a claim: description and comments.
- New issue: `confidential=true`; one status label, `status-todo` or `status-in-progress`.
- fp: read-only archive; moved issues carry their fp ID.

## Rules

Gate: local
Verify: .fleet-ci/gate auto

- Git follows the house `agent-workflow` skill.
- `data-raw/mirror-drain.sh` pushes with `--no-verify`: an agent asks the owner first.
- Transcripts under `docs/`: record of their run, never edited to a later state.
- Remaining `github.com` strings: third-party provenance or transcripts; they stay.

For the gate, hooks, CI tiers and a red gate on an untouched tree, see `design/ci.md`.
For `NEWS.md` bullets and what not to commit, see `CONTRIBUTING.md`.
For the epistemic rules this project works by, see `docs/working-method.md`.
For remotes, mirrors and the historical tracker snapshot, see `docs/remotes-and-backups.md`.
For the verify gate's history and dependency floors, see `docs/verification-gates.md`.
For design decisions, see `docs/architecture.md`.
