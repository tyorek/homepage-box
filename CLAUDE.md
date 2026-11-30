# Rules for working on the Homepage container (CT 111)

- This repo is the source of truth for the files in `manifest.tsv`. Change them here, commit, run
  `bash tests/run.sh`, build with `deploy/build.sh`, install with `deploy/install.sh` (dry run first).
- No patch scripts, no editing files on the container by hand, no `.pre-*` backups; git is the history.
  If the container drifted, pull a snapshot into a commit before changing anything.
- Every new file goes into `manifest.tsv` (the tests fail on a tracked file that isn't listed).
- Credentials stay in `/etc/homepage/secrets.env`; config uses `{{HOMEPAGE_VAR_...}}` (the tests fail on a literal one).
- Record design decisions as ADRs in the workspace's `ADRs/Scripts - Homepage Box/` folder.
