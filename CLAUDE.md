# Homepage container (CT 111)

Rules (ADRs in the workspace's `ADRs/Scripts - Homepage Box/homepage-box-platform/`):
- This repo is the source of truth for `manifest.tsv`: change, commit, `bash tests/run.sh`, `deploy/build.sh`, `deploy/install.sh` dry run first (0001)
- Every new installed file goes in `manifest.tsv` (0001)
- Credentials only in `/etc/homepage/secrets.env`, referenced as `{{HOMEPAGE_VAR_...}}` (0002)
- The installer keeps three backups and lists stray files; `--apply --prune-strays` removes them (0003)
