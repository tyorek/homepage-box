#!/bin/bash
# tests/run.sh -- offline checks for the Homepage container (CT 111) code and config. Touches nothing live.
set -uo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"; cd "$ROOT"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   $*"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL $*"; }

echo "== manifest"
while IFS=$'\t' read -r src dst mode owner restart; do
    case "$src" in ''|\#*) continue;; esac
    [ -f "$src" ] && ok "$src present" || bad "$src listed in manifest.tsv but missing"
    [[ "$mode" =~ ^[0-7]{3,4}$ ]] || bad "$src: mode '$mode'"
    [[ "$owner" =~ ^[a-z_][a-z0-9_-]*:[a-z_][a-z0-9_-]*$ ]] || bad "$src: owner '$owner'"
    [[ "$dst" == /* ]] || bad "$src: install path must be absolute"
done < manifest.tsv
for f in $(git ls-files 2>/dev/null | grep -vE '^(tests|deploy)/|^manifest.tsv$|^README.md$|^LICENSE$|^CLAUDE.md$|^\.gitignore$|^viewer/links.tsv$'); do
    grep -q "^$f	" manifest.tsv || bad "$f is tracked but not in manifest.tsv (it would never be installed)"
done

echo "== programs"
for f in lab-graphs/lab-graphs dns-probe/dns-probe; do
    python3 -c "import sys; compile(open(sys.argv[1]).read(), sys.argv[1], 'exec')" "$f" && ok "$f compiles" || bad "$f does not compile"
done

echo "== Homepage config"
python3 - <<'PY' || FAIL=$((FAIL+1))
import glob, re, sys
try:
    import yaml
except ImportError:
    print("  skip YAML parsing (python3-yaml not installed here)"); yaml = None
bad = 0
for f in sorted(glob.glob("homepage/config/*.yaml")):
    text = open(f).read()
    if yaml:
        try: yaml.safe_load(text); print(f"  ok   {f} parses")
        except Exception as e: print(f"  FAIL {f}: {e}"); bad += 1
    for n, line in enumerate(text.splitlines(), 1):
        m = re.match(r"\s*(password|key|token|secret|apikey|api_key)\s*:\s*(\S.*)$", line, re.I)
        if m and "{{HOMEPAGE_VAR_" not in m.group(2):
            print(f"  FAIL {f}:{n}: literal {m.group(1)} -- use a {{{{HOMEPAGE_VAR_...}}}} reference and secrets.env"); bad += 1
print(f"  ok   no literal credentials in homepage/config" if not bad else "")
sys.exit(1 if bad else 0)
PY

echo "== units and pages"
for u in $(git ls-files '*.service' '*.timer' 2>/dev/null); do
    if grep -qE '^\[(Service|Timer)\]' "$u" && ! grep -qE '^ExecStart=.*\$\(' "$u"; then ok "$u"; else bad "$u has no [Service]/[Timer] section"; fi
done
for h in viewer/www/*.html; do
    o=$(grep -o '<script' "$h" | wc -l); c=$(grep -o '</script>' "$h" | wc -l)
    if grep -qi '</html>' "$h" && [ "$o" -eq "$c" ]; then ok "$h complete"; else bad "$h looks truncated (</html> or <script> pairs)"; fi
done
while IFS=$'\t' read -r name target; do case "$name" in ''|\#*) continue;; esac
    [[ "$target" == /* && "$name" != */* ]] && ok "link $name -> $target" || bad "viewer/links.tsv line '$name'"; done < viewer/links.tsv

echo "== $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
