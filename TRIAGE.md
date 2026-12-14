# Triage: Metasploitable 2 (172.18.0.16)

Scan: OpenVAS 23.51 (Greenbone Community Feed), Full and fast with Nmap port discovery, unauthenticated. Run 1 Nov 2026, 17:00 to 17:36 UTC. Full output in [`reports/before-2026-11-01.*`](reports/).

Update 14 Dec 2026: fixes applied and checked with a rescan. See [Before and after](#before-and-after) and the tracker at the bottom.

OpenVAS reported 66 findings above log level: **10 critical, 11 high, 39 medium, 6 low**, across 23 open ports. Most of that is noise around the same handful of root causes, so I grouped the findings by root cause and ranked them by what an attacker on the network could actually do, not just by CVSS.

## How I ranked

1. Impact first. Unauthenticated remote root beats everything. Then remote code execution as a service user, then credential exposure, then weaknesses that need an attacker already in the middle.
2. Proof beats inference. Findings where the scanner actually ran a command or logged in (QoD 95 to 99) rank above version-banner matches (QoD 70 to 80).
3. CVSS breaks ties. I moved two findings away from their score: Samba is only 6.0 in OpenVAS but gives a root shell, so it goes up. OS end of life is 10.0 but isn't an exploit on its own, so I treat it as the platform fix behind everything else.

## Ranked findings

| # | Finding | Port | CVSS | Why it ranks here |
|---|---|---|---|---|
| 1 | Ingreslock backdoor | 1524 | 10.0 | Bind shell. Scanner sent `id;` and got `uid=0(root)` back. No exploit needed, just connect |
| 2 | vsftpd 2.3.4 backdoor (CVE-2011-2523) | 21, 6200 | 9.8 | Active check triggered the backdoor and opened a shell on 6200 |
| 3 | rlogin / rsh / rexec with no password | 512-514 | 10.0 | Root login with no password confirmed on rlogin, all three in cleartext |
| 4 | Samba usermap_script RCE (CVE-2007-2447) | 445 | 6.0 | Scanner made the host ping it back. Runs as root on this box, score undersells it |
| 5 | DistCC RCE (CVE-2004-2687) | 3632 | 9.3 | Ran `id` as `daemon`. Easy foothold, then local privesc on an old kernel |
| 6 | dRuby RCE | 8787 | 10.0 | Arbitrary syscalls despite `$SAFE` mode |
| 7 | UnrealIRCd 3.2.8.1 backdoor (CVE-2010-2075) | 6667, 6697 | 7.5 / 8.1 | Trojaned build, remote command execution |
| 8 | Default and weak credentials | 21, 2121, 5432 | 9.0 / 7.5 | `postgres:postgres` on PostgreSQL, `msfadmin:msfadmin` and others on FTP |
| 9 | Web apps: TWiki (CVE-2008-5304/5305), PHP-CGI (CVE-2012-1823), WebDAV PUT, phpinfo | 80 | 10.0 / 7.5 | Code execution through outdated apps, and the scanner uploaded a file via PUT to `/dav/` |
| 10 | Ubuntu 8.04 end of life | n/a | 10.0 | No patches since 2013. Root cause for most of the above |
| 11 | Cleartext and weak crypto: Telnet, FTP, SSLv2/3, weak SSH KEX, expired certs, OpenSSL CCS (CVE-2014-0224) | 22, 23, 25, 5432 | 4.3 to 7.4 | Needs an attacker in path. Fix after the shells are gone |
| 12 | Info leaks: anonymous FTP, SMTP VRFY/EXPN, TRACE, browsable `/doc` | 21, 25, 80 | 5.0 to 6.4 | Helps recon, low direct impact |

## What I'd do first

Items 1 to 7 each give a remote shell with no credentials. On a real network I'd treat this host as already compromised: isolate it, then rebuild it rather than patch it, because a backdoored FTP server and an open root shell mean nothing on the disk can be trusted. Rotate every credential that has ever touched it.

## Limits of this scan

- Unauthenticated, so local package vulnerabilities aren't covered. The real count is higher.
- Tomcat (8180), VNC (5900), X11 (6000) and AJP (8009) weren't running in the container during the final scan, so their known issues (Tomcat manager default creds, VNC password `password`) don't appear here.
- Version-only findings (QoD 70 to 80) weren't manually verified.
- For the rescan I stopped Tomcat, VNC/X11 and the Java RMI registry too, so the after scan covers the same services as the before scan (RMI only had a log-level result).

## Remediation tracker

Also in [`remediation-tracker.csv`](remediation-tracker.csv) so it can be imported into a spreadsheet or ticketing tool. Target dates follow a 7 / 30 / 90 day SLA for critical / high / medium from the scan date.

I applied the fixes on 14 Dec 2026 with [`lab/remediate.sh`](lab/remediate.sh) (one commented block per row) and confirmed them with a rescan the same day. That's after the 8 Nov and 1 Dec targets, so R-01 to R-09 were closed late. A row is only Closed if the rescan no longer reports it. Rows the rescan still flags stay Open with the reason.

| ID | Finding (#) | Severity | What I did | Target | Status | Verified on rescan |
|---|---|---|---|---|---|---|
| R-01 | Ingreslock backdoor (1) | Critical | Commented out the `ingreslock` line in `/etc/inetd.conf` | 2026-11-08 | Closed 2026-12-14 (late) | 1524 closed, no finding |
| R-02 | vsftpd backdoor (2) | Critical | Disabled vsftpd in xinetd and stopped proftpd. Nothing on the box needs FTP | 2026-11-08 | Closed 2026-12-14 (late) | 21, 2121 and 6200 closed, no finding |
| R-03 | r-services (3) | Critical | Commented out rsh, rlogin and rexec in inetd | 2026-11-08 | Closed 2026-12-14 (late) | 512-514 closed |
| R-04 | Samba RCE (4) | Critical | Removed `username map script` from `smb.conf` and restarted Samba | 2026-11-08 | Closed 2026-12-14 (late) | Active check negative, 445 still open |
| R-05 | DistCC (5) | Critical | Stopped distccd, set `STARTDISTCC="false"` | 2026-11-08 | Closed 2026-12-14 (late) | 3632 closed |
| R-06 | dRuby (6) | Critical | Stopped the DRb service and removed it from `rc.local` | 2026-11-08 | Closed 2026-12-14 (late) | 8787 closed |
| R-07 | UnrealIRCd (7) | Critical | Stopped UnrealIRCd and removed it from `rc.local` | 2026-11-08 | Closed 2026-12-14 (late) | 6667/6697 closed |
| R-08 | Default credentials (8) | Critical | Random passwords for msfadmin, postgres, service, user and root, and for the PostgreSQL `postgres` role. PostgreSQL and MySQL bound to 127.0.0.1 | 2026-11-08 | Closed 2026-12-14 (late) | No default-login findings, 3306/5432 not reachable |
| R-09 | Web apps (9) | High | Removed TWiki, phpinfo.php, `/dav` and the DAV modules, plus Mutillidae, DVWA, TikiWiki and phpMyAdmin. Blocked PHP-CGI query-string arguments (CVE-2012-1823) with a rewrite rule | 2026-12-01 | Closed 2026-12-14 (late) | No high or critical web findings |
| R-10 | OS end of life (10) | High | Nothing possible in place | 2026-12-01 | Open | Still reported (CVSS 10.0). Needs a rebuild on a supported Ubuntu LTS |
| R-11 | Cleartext and weak crypto (11) | Medium | Telnet and FTP off, Postfix stopped, PostgreSQL off the network, so the SSL/TLS and cert findings on 25 and 5432 are gone | 2027-01-30 | Open | SSH on 22 still offers weak KEX, host key, cipher and MAC algorithms. OpenSSH 4.7 can't drop them, so this waits for R-10 |
| R-12 | Info leaks (12) | Medium | Anonymous FTP and SMTP VRFY/EXPN gone with those services. TRACE off (405) and the `/doc` alias removed | 2027-01-30 | Open | Apache httpOnly cookie disclosure (CVE-2012-0053) and TCP/ICMP timestamps still reported. Needs a newer Apache and host firewall rules |

## Before and after

Same scan config, port list and QoD filter (70) both times. The feed was newer for the rescan, so a few checks may differ, but every finding left in the after report was already in the before report.

| | Before (1 Nov 2026) | After (14 Dec 2026) |
|---|---|---|
| Critical | 10 | 1 |
| High | 11 | 0 |
| Medium | 39 | 4 |
| Low | 6 | 3 |
| Total | 66 | 8 |
| Open ports | 23 | 6 |

The one critical left is the OS end-of-life finding (R-10). Open ports after: 22, 80, 111, 139, 445, and 137/udp. Reports: [`reports/before-2026-11-01.*`](reports/) and [`reports/after-2026-12-14.*`](reports/).

My first verification scan that day still showed phpinfo() output and file inclusion under `/mutillidae/`, so I removed the remaining training apps and scanned again. The after report is that second scan.
