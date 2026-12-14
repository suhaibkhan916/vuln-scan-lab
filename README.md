# Vulnerability scan lab: OpenVAS vs Metasploitable 2

I set up Greenbone OpenVAS and a deliberately vulnerable Metasploitable 2 host in Docker, scanned it, and wrote up the results the way I would for a real team: a ranked triage on one page and a remediation tracker with owners, deadlines and a way to verify each fix. Then I applied the fixes and rescanned to prove which ones worked.

## Results at a glance

| | |
|---|---|
| Target | Metasploitable 2 (Ubuntu 8.04), 23 open ports |
| Scanner | OpenVAS 23.51, Greenbone Community Feed, Full and fast |
| Findings before (1 Nov 2026) | 10 critical, 11 high, 39 medium, 6 low (66), 23 open ports |
| Findings after (14 Dec 2026) | 1 critical, 0 high, 4 medium, 3 low (8), 6 open ports |
| Tracker | 9 of 12 rows closed and verified, 3 open with a reason |
| Worst | Root shells with no credentials on 1524 (ingreslock), 21 (vsftpd backdoor), 513 (rlogin) and 445 (Samba) |

The triage is in [TRIAGE.md](TRIAGE.md). The short version: seven separate services hand out a remote shell without credentials, so on a real network this box should be isolated and rebuilt, not patched.

## Remediation and rescan

[`lab/remediate.sh`](lab/remediate.sh) applies the fixes, with one commented block per tracker row. Ubuntu 8.04 gets no updates, so most fixes switch off or lock down the service instead of patching it. I ran it on 14 Dec 2026 and rescanned with the same config.

| | Before | After |
|---|---|---|
| Critical | 10 | 1 |
| High | 11 | 0 |
| Medium | 39 | 4 |
| Low | 6 | 3 |
| Total | 66 | 8 |
| Open ports | 23 | 6 |

All the remote shells are gone. What's left is the end-of-life OS (critical, can't be fixed without a rebuild), old SSH algorithms that OpenSSH 4.7 can't turn off, and a few low-impact info leaks. Those three rows stay Open in the tracker. I only closed rows the rescan no longer reports.

## What's in the repo

```
TRIAGE.md                 one-page ranked triage + remediation tracker
remediation-tracker.csv   same tracker, for a spreadsheet or ticketing tool
reports/before-2026-11-01.*  first scan (PDF, CSV, XML)
reports/after-2026-12-14.*   rescan after the fixes
docs/setup.md             how I built the lab, and what went wrong
docs/scan.md              scan settings and the exact GMP commands
lab/remediate.sh          the fixes, one block per tracker row
lab/                      compose files and helper scripts to reproduce it
```

## How I approached the triage

OpenVAS gives you a long list sorted by CVSS, which isn't the same as a priority list. A few things I did differently:

- I grouped findings by root cause. 66 findings collapse into 12 actual problems; five SSL/TLS findings on the same port are one fix, so they get one ticket.
- I ranked by what an attacker gets. An unauthenticated root shell ranks above a 10.0 version-banner match. The Samba bug scores 6.0 in OpenVAS, but the active check proved command execution and smbd runs as root on this box, so I moved it up to #4.
- Findings where the scanner actually ran `id` or logged in (QoD 95 to 99) count for more than version guesses (QoD 70 to 80).
- Each tracker row says how to confirm the fix on the next scan, as well as what to change.

## Things that went wrong (and what I learned)

This took several attempts. The full notes are in [docs/setup.md](docs/setup.md), but the useful lessons were:

- The Greenbone feed is big. Images plus feed come to roughly 20 GB, and the database keeps growing during the CVE import. Docker crashed twice when C: ran low, and the first time it took all the containers with it. Check disk space before you start.
- IPs can change after a restart. When Docker came back, compose put the network on a new subnet. My first "finished" scan had hit an empty address and returned three info results. The traceroute result (scanner on `172.18.x`, target on `172.19.x`) gave it away.
- An empty scan doesn't mean a clean host. The next scan reached the right IP and still found no open ports. `nmap` from inside the scanner container saw them fine, so I switched the scan config's port scanner from the built-in TCP scanner to the Nmap wrapper. The rerun found 23 open ports and 66 findings.
- Old tools bite. The first run of my fix script half-failed because Ubuntu 8.04's `sed` doesn't know `-E` (it wants `-r`), and Apache wouldn't start after I disabled WebDAV until I also removed `dav_lock` and the `DAV On` line. I checked each fix with `netstat` and test requests before rescanning.
- One rescan wasn't enough. The first verification scan still found phpinfo() and file inclusion under `/mutillidae/`, so I removed the rest of the training web apps and scanned again.

The habit I'm keeping from this: when a scan comes back suspiciously clean, prove the scanner can see the target before trusting the result.

## Reproducing it

You need Docker Desktop and about 30 GB of free disk.

```bash
cd lab
docker compose up -d
```

Wait for the feed to load (see [docs/setup.md](docs/setup.md)), then follow [docs/scan.md](docs/scan.md) to create the target and task, and export the report with:

```bash
python export_report.py REPORT_ID ../reports before-YYYY-MM-DD
```

To apply the fixes and rescan, run this from `lab/` and then start a new task with the same config:

```bash
docker compose exec -T metasploitable sh < remediate.sh
```

The fixes live inside the container, so recreating it brings the vulnerable services back. Run the script again after any restart.

The Metasploitable container publishes no ports to the host. Only the scanner can reach it, on the internal Docker network. Don't expose it anywhere else.

## Tools

Greenbone Community Edition (OpenVAS, gvmd, ospd-openvas), gvm-tools / GMP, Docker Compose, Nmap, Python for the report export.
