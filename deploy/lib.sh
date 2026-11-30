# deploy/lib.sh -- helpers for deploy/install.sh, kept apart so tests/run.sh can exercise them.

# stray_files STAGE WWW ROOTDIR: viewer files that manifest.tsv, links.tsv and published.txt don't account for, and leftovers in
# root's home (patch scripts, .pre-/.bak copies, old build tarballs). Prints one path per line.
stray_files() {
    local stage="$1" www="$2" root="$3" f name
    for f in "$www"/*; do
        [ -e "$f" ] || [ -L "$f" ] || continue; name=$(basename "$f")
        cut -f2 "$stage/manifest.tsv" | grep -qx "/srv/digest/www/$name" && continue
        cut -f1 "$stage/viewer/links.tsv" | grep -qx "$name" && continue
        grep -v '^#' "$stage/viewer/published.txt" 2>/dev/null | grep -qx "$name" && continue
        echo "$f"
    done
    find "$root" -maxdepth 1 -type f \( -name '*.py' -o -name '*.pre-*' -o -name '*.bak*' -o -name 'homepage-*.tgz' \) 2>/dev/null | sort
}

# prune_backups DIR KEEP: keep the newest KEEP install backups.
prune_backups() {
    ls -1t "$1"/homepage-before-*.tgz 2>/dev/null | tail -n +"$(( $2 + 1 ))" | while IFS= read -r f; do
        rm -f -- "$f"; echo "pruned $(basename "$f")"
    done
}
