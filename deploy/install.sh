#!/bin/bash
# deploy/install.sh TARBALL [--apply] -- install a build on the Homepage container (CT 111), as root.
# Dry run by default: tests in staging, which files and links would change, and which services would
# restart. --apply also creates missing service users, backs up every file it replaces, installs with
# the manifest's mode and owner, fixes the viewer links, reloads systemd and restarts only the
# services whose files changed, and keeps the newest KEEP_BACKUPS (3) backups. Never touches
# /etc/homepage/secrets.env or the published data. Stray files (viewer files nothing installs, leftover
# scripts and copies in /root) are listed; --apply --prune-strays removes them.
set -euo pipefail
tgz="${1:?usage: install.sh homepage-<rev>.tgz [--apply [--prune-strays]]}"; apply="${2:-}"; prune="${3:-}"
KEEP_BACKUPS="${KEEP_BACKUPS:-3}"
STAGE=/root/homepage-staging; BK=/root/homepage-backups
[ "$(id -u)" -eq 0 ] || { echo "run as root"; exit 1; }
rev=$(basename "$tgz" .tgz); rm -rf "$STAGE"; mkdir -p "$STAGE" "$BK"
tar xzf "$tgz" -C "$STAGE" --strip-components=1
echo "== tests in staging"; (cd "$STAGE" && bash tests/run.sh | tail -1) || { echo "tests failed, nothing installed"; exit 1; }

changed=(); restarts=(); units=0
while IFS=$'\t' read -r src dst mode owner restart; do
    case "$src" in ''|\#*) continue;; esac
    if ! cmp -s "$STAGE/$src" "$dst" || [ "$(stat -c '%a %U:%G' "$dst" 2>/dev/null)" != "$mode $owner" ]; then
        changed+=("$src	$dst	$mode	$owner"); [ "$restart" != "-" ] && restarts+=("$restart")
        case "$dst" in *.service|*.timer) units=1;; esac
    fi
done < "$STAGE/manifest.tsv"
echo "== files that would change (${#changed[@]})"; for c in "${changed[@]}"; do echo "  $(cut -f2 <<<"$c")"; done
links=()
while IFS=$'\t' read -r name target; do case "$name" in ''|\#*) continue;; esac
    [ "$(readlink "/srv/digest/www/$name" 2>/dev/null)" = "$target" ] || links+=("$name	$target"); done < "$STAGE/viewer/links.tsv"
echo "== viewer links to fix (${#links[@]})"; for l in "${links[@]}"; do echo "  /srv/digest/www/${l%%	*} -> ${l#*	}"; done
mapfile -t restarts < <(printf '%s\n' "${restarts[@]}" | sort -u | grep .)
echo "== services to restart: ${restarts[*]:-(none)}"
. "$STAGE/deploy/lib.sh"
mapfile -t strays < <(stray_files "$STAGE" /srv/digest/www /root | grep -v "^$(readlink -f "$tgz")\$")
echo "== stray files (${#strays[@]}; --prune-strays removes them)"; [ ${#strays[@]} -eq 0 ] || printf '  %s\n' "${strays[@]}"
[ "$apply" = "--apply" ] || { echo "dry run only; add --apply to install $rev"; exit 0; }

for u in labgraphs dnsprobe kumaboard hcmsboard; do id "$u" >/dev/null 2>&1 || useradd -r -M -d /nonexistent -s /usr/sbin/nologin "$u"; done
id digest >/dev/null 2>&1 || useradd -r -m -d /srv/digest -s /bin/sh digest
install -d -m 755 -o root -g root /srv/digest/www; install -d -m 755 -o digest -g digest /srv/digest/incoming
ts=$(date +%Y%m%d-%H%M%S); backup="$BK/homepage-before-$rev-$ts.tgz"
mapfile -t olds < <(for c in "${changed[@]}"; do d=$(cut -f2 <<<"$c"); [ -e "$d" ] && echo "${d#/}"; done)
[ "${#olds[@]}" -gt 0 ] && tar czf "$backup" -C / "${olds[@]}" || echo "(nothing to back up)"
for c in "${changed[@]}"; do IFS=$'\t' read -r src dst mode owner <<<"$c"
    install -D -m "$mode" -o "${owner%%:*}" -g "${owner#*:}" "$STAGE/$src" "$dst"; done
for l in "${links[@]}"; do ln -sfn "${l#*	}" "/srv/digest/www/${l%%	*}"; done
[ "$units" -eq 1 ] && systemctl daemon-reload
for s in "${restarts[@]}"; do systemctl is-enabled -q "$s" 2>/dev/null || { systemctl enable "$s" && echo "enabled $s"; }
    systemctl restart "$s" && echo "restarted $s"; done
if [ "$prune" = "--prune-strays" ]; then for f in "${strays[@]}"; do rm -f -- "$f" && echo "removed $f"; done; fi
prune_backups "$BK" "$KEEP_BACKUPS"
echo "$rev $(date -Is)" > /etc/homepage-box-DEPLOYED; rm -rf "$STAGE"
echo "installed $rev. Rollback: tar xzf $backup -C / && systemctl daemon-reload && systemctl restart ${restarts[*]:-<service>}"
