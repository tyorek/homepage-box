#!/bin/bash
# deploy/build.sh -- package the committed tree for CT 111 (refuses uncommitted changes or failing tests).
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"; cd "$ROOT"
[ -z "$(git status --porcelain)" ] || { echo "refusing: uncommitted changes (commit first)"; exit 1; }
bash tests/run.sh >/dev/null || { echo "refusing: tests/run.sh failed"; exit 1; }
rev=$(git rev-parse --short HEAD); mkdir -p build
git archive --format=tar --prefix="homepage-$rev/" HEAD | gzip -9 > "build/homepage-$rev.tgz"
sha256sum "build/homepage-$rev.tgz" | sed "s#build/##" > "build/homepage-$rev.tgz.sha256"
echo "built build/homepage-$rev.tgz ($(stat -c %s "build/homepage-$rev.tgz") bytes); install on CT 111 with deploy/install.sh (dry run, then --apply)"
