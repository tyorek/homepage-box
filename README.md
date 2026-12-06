# Homepage container (CT 111) -- source of truth

> Source of truth for the home-lab dashboard container: Homepage config, the lab-graphs and dns-probe collectors, and the digest viewer pages, deployed from a manifest with a test gate and a dry-run-first installer. It supersedes the matching pieces in [lab-monitoring](https://github.com/tyorek/lab-monitoring) and the viewer in [daily-digest](https://github.com/tyorek/daily-digest).

Code and config for the Homepage container (`homepage`, 192.168.99.8), under git. `manifest.tsv`
says where every file installs, with its mode, owner and the service to restart when it changes.
The installed revision is recorded in `/etc/homepage-box-DEPLOYED` on the container.

| Component | Files | Runs as |
|---|---|---|
| lab-graphs | `lab-graphs/lab-graphs` (collector), `lab-graphs.service` | `labgraphs`, long-running, writes `/var/lib/lab-graphs/graphs.json` |
| dns-probe | `dns-probe/dns-probe`, `.service`, `.timer` | `dnsprobe`, every minute, writes `/var/lib/dns-probe/dns.json`, including days left on each DoT certificate as served; pushes the `KUMA_PUSH_CERT_<NODE>` monitors from `/etc/homepage/secrets.env` (down at 14 days or less) |
| kuma-board | `kuma-board/kuma-board`, `.service`, `.timer` | `kumaboard`, every 30 s, reads Kuma's public status-page API for "lab" and writes `/var/lib/kuma-board/kuma.json` for `viewer/www/kuma.html` (the Homepage Uptime Kuma tile) |
| hcms-board | `hcms-board/hcms-board`, `.service`, `.timer` | `hcmsboard`, every 60 s, logs in to HCMS (192.168.99.12:8741) as the read-only `homepage` viewer and writes counts only to `/var/lib/hcms-board/hcms.json` for the Homepage HCMS tile (hcms-monitoring 0001) |
| viewer | `viewer/www/*.html`, `digest-viewer.service`, `viewer/links.tsv` | `nobody`, static server on :8090 |
| Homepage | `homepage/config/*`, `homepage.service` | `homepage`, port 3000 |

Not in git: `/etc/homepage/secrets.env` (every credential; config refers to it as `{{HOMEPAGE_VAR_...}}`)
and the data the agents publish into `/srv/digest/incoming/` (linked from the viewer by `viewer/links.tsv`).

## Changing something

Edit here, commit, `bash tests/run.sh`, `deploy/build.sh`, then on CT 111 run `deploy/install.sh <tgz>`
(dry run) and `deploy/install.sh <tgz> --apply`. It backs up every file it replaces and prints the
rollback, keeping the newest three backups. The dry run lists stray files (viewer files nothing installs,
leftover scripts and copies in /root); `--apply --prune-strays` removes them. No patch scripts and no
`.pre-*` copies on the box: the history is git.

Package dependencies (installed once when the container was built): `knot-dnsutils`, `python3-yaml`,
`rsync`, `openssh-server`, Node.js with pnpm for Homepage.

---

*Published from a home lab. Site identifiers are sanitized: public IPv4 uses the documentation ranges (203.0.113.0/24, 198.51.100.0/24), public IPv6 uses `2001:db8::/32`, the ULA prefix is `fd12:3456:789a::/48`, domains are `example.com` / `home.arpa`, and MAC addresses, Wi-Fi SSIDs, serials, keys and names are replaced. RFC 1918 addresses are left as they are so the layouts still read. Credentials are never in these files; scripts read them from `agent.env`, `secrets.env` or token files that are not published. History starts at this import; the private working history is not published.*

## Disclaimer

This repository is shared **as is**, for reference and learning. It is a personal home-lab project, not a product, and it comes with no support.

- **No warranty.** Everything here (code, configurations, scripts, rules and documentation) is provided without warranty of any kind, express or implied, including fitness for a particular purpose. It may contain bugs, errors or omissions.
- **No commitment to maintain.** The author makes no commitment to fix bugs, answer questions, upgrade or update this repository beyond what is provided here. Any future updates are made purely on a voluntary basis, at the author's sole discretion, and may stop at any time.
- **You are solely responsible.** Any review, adaptation, configuration, testing, deployment or operation of this material is solely the responsibility of the person using it. Bugs, fixes and updates in your environment are yours to handle.
- **No liability.** To the fullest extent permitted by law, the author is not liable for any damages or losses of any kind arising from the use or misuse of this material, including but not limited to outages, data loss, security incidents, lost revenue, damage to hardware or other property, and any physical or digital harm.
- **Test before you trust.** Several scripts change firewalls, routers, DNS, authentication or system services. Read them, adapt them to your network, test them in a lab, and keep backups and a rollback path before running anything in production.

## License

The code and documentation in this repository are released under the [MIT License](LICENSE), an open-source license, unless a file or folder states otherwise.
