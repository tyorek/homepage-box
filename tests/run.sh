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
for f in $(git ls-files 2>/dev/null | grep -vE '^(tests|deploy)/|^manifest.tsv$|^README.md$|^LICENSE$|^CLAUDE.md$|^\.gitignore$|^viewer/links.tsv$|^viewer/published.txt$'); do
    grep -q "^$f	" manifest.tsv || bad "$f is tracked but not in manifest.tsv (it would never be installed)"
done

echo "== programs"
for f in lab-graphs/lab-graphs dns-probe/dns-probe kuma-board/kuma-board hcms-board/hcms-board; do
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

echo "== viewer pages are dark when opened on their own"
for f in viewer/www/*.html; do
    if grep -q 'transparent' "$f" && ! grep -q 'html.framed' "$f"; then bad "$f is transparent outside an iframe (white page in a browser)"
    else ok "$f has a dark background outside an iframe"; fi
done

echo "== dns-probe certificate check"
out=$(python3 - dns-probe/dns-probe <<'PY'
import http.server, importlib.machinery, importlib.util, json, os, sys, tempfile, threading
st = tempfile.mkdtemp(); os.environ["STATE_DIRECTORY"] = st
spec = importlib.util.spec_from_loader("dp", importlib.machinery.SourceFileLoader("dp", sys.argv[1]))
dp = importlib.util.module_from_spec(spec); spec.loader.exec_module(dp)
got = []
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self): got.append(self.path); self.send_response(200); self.end_headers(); self.wfile.write(b"{}")
    def log_message(self, *a): pass
srv = http.server.HTTPServer(("127.0.0.1", 0), H); threading.Thread(target=srv.serve_forever, daemon=True).start()
os.environ["KUMA_PUSH_CERT_SECNODETLS"] = f"http://127.0.0.1:{srv.server_port}/api/push/x?status=up&msg=OK"
r = {"secnodetls": {"transport": "DoT 853", "cert_days": 89}, "bunode1": {"transport": "DNS 53"}}
dp.push_certs(r, 1000); dp.push_certs(r, 1500)          # second run inside the hour, same state: no push
r["secnodetls"]["cert_days"] = 10; dp.push_certs(r, 1600)  # state change: pushes at once
print(json.dumps([dp.cert_state(15)[0], dp.cert_state(14)[0], dp.cert_state(None)[0], len(got),
                  "status=up" in got[0], "status=down" in got[1], "10+days" in got[1]]))
PY
)
[ "$out" = '["up", "down", "down", 2, true, true, true]' ] && ok "cert check: down at 14 days or unreadable, pushes hourly or on change, only DoT nodes" || bad "cert check: $out"

echo "== kuma-board"
out=$(python3 - kuma-board/kuma-board <<'PY'
import importlib.machinery, importlib.util, json, sys
spec = importlib.util.spec_from_loader("kb", importlib.machinery.SourceFileLoader("kb", sys.argv[1]))
kb = importlib.util.module_from_spec(spec); spec.loader.exec_module(kb)
page = {"config": {"title": "Lab"}, "publicGroupList": [{"name": "Agents", "monitorList": [
    {"id": 1, "name": "wazuh-triage", "type": "push"}, {"id": 2, "name": "pibox SMB", "type": "port"}, {"id": 3, "name": "new one"}]}]}
hb = {"heartbeatList": {"1": [{"status": 1, "time": "t1"}], "2": [{"status": 1}, {"status": 0, "time": "t2", "ping": 4}]},
      "uptimeList": {"1_24": 1, "2_24": 0.5}}
d = kb.build(page, hb)
print(json.dumps([d["total"], d["counts"]["up"], d["counts"]["down"], d["counts"]["unknown"], d["uptime_24h"],
                  d["groups"][0]["monitors"][1]["beats"]]))
PY
)
[ "$out" = '[3, 1, 1, 1, 75.0, ["u", "d"]]' ] && ok "kuma-board counts every status-page monitor, its state and uptime" || bad "kuma-board build: $out"

echo "== hcms-board"
out=$(python3 - hcms-board/hcms-board <<'PY'
import http.server, importlib.machinery, importlib.util, json, os, sys, tempfile, threading
st = tempfile.mkdtemp(); os.environ["STATE_DIRECTORY"] = st; os.environ["HOMEPAGE_VAR_HCMS_VIEWER_PASSWORD"] = "pw"
seen = {"login": 0, "methods": set()}
class H(http.server.BaseHTTPRequestHandler):
    def reply(self, code, obj):
        self.send_response(code); self.send_header("Content-Type", "application/json"); self.end_headers(); self.wfile.write(json.dumps(obj).encode())
    def do_POST(self):
        seen["methods"].add("POST " + self.path); n = int(self.headers["Content-Length"])
        b = json.loads(self.rfile.read(n)); seen["login"] += 1
        if b != {"username": "homepage", "password": "pw"}: return self.reply(401, {})
        self.send_response(200); self.send_header("Content-Type", "application/json")
        self.send_header("Set-Cookie", "hcms_session=t%d; HttpOnly; Path=/; SameSite=lax" % seen["login"]); self.end_headers()
        self.wfile.write(json.dumps({"user": {"username": "homepage", "role": "viewer"}}).encode())
    def do_GET(self):
        if self.path.startswith("/api/push/"): seen.setdefault("push", []).append(self.path); return self.reply(200, {"ok": True})
        seen["methods"].add("GET " + self.path)
        if self.headers.get("Authorization") != "Bearer t%d" % seen["login"]: return self.reply(401, {})
        if self.path == "/api/dashboard": return self.reply(200, {"devices": 3, "compliance": {"compliant": 1, "drift": 1, "findings": 0, "unknown": 0, "error": 0, "baseline pending approval": 1}, "running_jobs": 0})
        self.reply(200, [{"name": "rtr", "last_backup_at": "2026-12-06T04:00:00Z", "last_backup_status": "ok"},
                         {"name": "dc01", "last_backup_at": "2026-12-06T04:10:00Z", "last_backup_status": "failed"}])
    def log_message(self, *a): pass
srv = http.server.HTTPServer(("127.0.0.1", 0), H); threading.Thread(target=srv.serve_forever, daemon=True).start()
os.environ["HCMS_URL"] = f"http://127.0.0.1:{srv.server_port}"; os.environ["KUMA_PUSH_HCMS_PENDING"] = f"http://127.0.0.1:{srv.server_port}/api/push/T?status=up"
spec = importlib.util.spec_from_loader("hb", importlib.machinery.SourceFileLoader("hb", sys.argv[1]))
hb = importlib.util.module_from_spec(spec); spec.loader.exec_module(hb)
r1 = hb.main(); d = json.load(open(os.path.join(st, "hcms.json")))
open(os.path.join(st, "token"), "w").write("expired"); r2 = hb.main()
text = open(os.path.join(st, "hcms.json")).read()
assert seen.get("push") and all("status=down" in p and "1+baseline" in p and p.count("?") == 1 for p in seen["push"]), seen.get("push")
st2 = tempfile.mkdtemp(); hb.OUT = os.path.join(st2, "hcms.json"); hb.TOKEN = os.path.join(st2, "token"); hb.PASSWORD = ""
hb.PASSWORD = "wrong"; hb.HOLD = os.path.join(st2, "login-hold"); n0 = seen["login"]
hb.main(); hb.main(); assert seen["login"] == n0 + 1 and "paused" in json.load(open(hb.OUT))["status"], (seen["login"], n0)
os.remove(hb.HOLD); hb.PASSWORD = ""
r3 = hb.main(); nodata = json.load(open(hb.OUT)); assert r3 == 1 and nodata["status"].startswith("no data") and nodata["devices"] == "-", nodata
print(json.dumps([r1, r2, d["devices"], d["compliant"], d["drift"], d["pending"], d["last_backup"],
                  seen["login"], sorted(m.split()[0] for m in seen["methods"]) == ["GET", "GET", "POST"], "rtr" in text,
                  oct(os.stat(os.path.join(st, "token")).st_mode & 0o777)]))
PY
)
[ "$out" = '[0, 0, 3, 1, 1, 1, "2026-12-06T04:10:00Z", 3, true, false, "0o600"]' ] && ok "hcms-board: viewer login, counts only, re-login on 401, token 0600, GETs only" || bad "hcms-board: $out"

echo "== deploy helpers"
. deploy/lib.sh
D=$(mktemp -d); mkdir -p "$D/www" "$D/root" "$D/bk"
touch "$D/www/index.html" "$D/www/old.html" "$D/www/attack-layer.json" "$D/root/fix_html.py" "$D/root/attack.html.pre-drill" "$D/root/notes.txt"
ln -s /srv/digest/incoming/news.md "$D/www/news.md"
out=$(stray_files "$ROOT" "$D/www" "$D/root")
grep -qx "$D/www/old.html" <<<"$out" && ok "a viewer file nothing installs is a stray" || bad "old.html not reported"
grep -qx "$D/www/index.html" <<<"$out" && bad "index.html (in the manifest) reported" || ok "manifest viewer files are not strays"
grep -q "news.md" <<<"$out" && bad "a links.tsv link reported" || ok "links.tsv links are not strays"
grep -q "attack-layer.json" <<<"$out" && bad "a published.txt data file reported" || ok "published.txt data files are not strays"
grep -qx "$D/root/fix_html.py" <<<"$out" && grep -qx "$D/root/attack.html.pre-drill" <<<"$out" && ok "leftover scripts and copies in root are strays" || bad "root leftovers not reported"
grep -q notes.txt <<<"$out" && bad "an ordinary file in root reported" || ok "other root files are left alone"
for i in 1 2 3 4 5; do touch -d "2026-11-0$i" "$D/bk/homepage-before-x$i.tgz"; done
prune_backups "$D/bk" 3 >/dev/null
[ "$(ls "$D/bk" | wc -l)" -eq 3 ] && [ -e "$D/bk/homepage-before-x5.tgz" ] && ok "prune keeps the newest three backups" || bad "backup pruning"
rm -rf "$D"

echo "== $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
