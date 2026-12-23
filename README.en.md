# Claude Environment Consistency Toolkit (Windows)

[中文说明](README.md)

![Stage 3 environment check, real run (IP redacted)](docs/images/stage3-check.png)

![Stage 2 environment configure, real run (IP and local paths redacted)](docs/images/stage2-configure.png)

When one machine runs one account, the environment signals have to agree with each other. If your exit IP is in the US but your timezone, region, language, DNS and system clock still say otherwise, that inconsistency is the loudest anomaly of all.

This toolkit splits "environment alignment" into three stages. All source code lives in a single file — no obfuscation, no telemetry, nothing phones home.


## The three stages

**Stage 1: Cleanup (optional)**
Scans and removes leftover Claude Code / Claude Desktop data: config directories, credentials, session history, caches, registry entries, MSIX sandbox data, and resets the Windows MachineGuid. Every item is listed first and only deleted after you confirm.

**Stage 2: Configure**
Aligns the machine with the current proxy exit IP: timezone, system clock calibration (multi-source NTP plus HTTPS reference-time drift verification), region (GeoID), preferred language, DNS servers, IPv6 and smart multi-homed DNS disabled, location sensors disabled, Chrome/Edge language and local-font-enumeration policies, WebRTC STUN firewall rule, and Claude shortcut launch parameters.

**Stage 3: Verify**
Re-checks exit IP, timezone offset, clock drift (≤5s to pass), region, language, DNS and browser policies, and prints a PASS / WARN summary.

## Usage

1. Prepare your network exit first (an AnyTLS chained-proxy template, `AnTSL.yaml`, is included — fill in your own nodes and import it into a Clash-family client).
2. Double-click `启动Claude工具箱.bat` and run as administrator.
3. Walk through the stages in order; stage 1 can be skipped, stages 2 and 3 are best run back to back.

Requirements: Windows 10 / 11, Windows PowerShell 5.1 (built in).

## Is your exit IP really residential?

Alignment only helps if the exit itself is trustworthy. Datacenter IPs sold as "residential" are the most common trap in this space. Verify before you buy or renew: cross-check on multiple sites, run the IPQuality script on the server, or query the `hosting` field and RDAP registration directly. See [docs/IP-CHECK.md](docs/IP-CHECK.md) (Chinese).

## ⚠️ Important

- **Stage 1 deletes data**: local sessions, MCP configs and login credentials are wiped. Back up anything you want to keep first (but never back up device identifiers such as deviceId / userId).
- **Stage 2 modifies system settings and does not auto-restore**: timezone, language, DNS, IPv6, browser policies. Manual restore steps are documented in [docs/RESTORE.md](docs/RESTORE.md) (Chinese). A dedicated machine or VM is recommended.
- This tool only aligns environment signals; it guarantees no account outcome. Follow the terms of the services you use.
- This project is not affiliated with Anthropic.

## Files

| File | Description |
| --- | --- |
| `Claude-Toolkit.cmd` | The toolkit itself; all three PowerShell stages embedded in plaintext for auditing |
| `启动Claude工具箱.bat` | Double-click launcher |
| `AnTSL.yaml` | AnyTLS chained-proxy template (front + exit), fields left blank for your own nodes |
| `docs/IP-CHECK.md` | How to verify a real residential IP |
| `docs/RESTORE.md` | What stage 2 changes and how to restore it |

## FAQ

**Clock calibration says NTP unconfirmed?**
Your proxy probably does not forward UDP 123. The script measures real drift against an HTTPS reference and reports it honestly instead of faking success; within 5 seconds is fine.

**Timezone check warns?**
Make sure the proxy exit is actually in effect (stage 3 prints the exit IP and its timezone), then re-run stage 2.

## Build something nicer on top of this

The toolkit is deliberately a single file with plaintext source, so it is easy to build on:

- **Layout**: the first half of `Claude-Toolkit.cmd` is a batch launcher; after `#==CLAUDE_TOOLKIT_POWERSHELL==` comes the PowerShell body, with the three stages stored as plaintext here-strings in `$script:StageSources` — edit the stage you want to change
- **Programmatic use**: `-Action Cleanup / Configure / Verify` runs a single stage; `-Action Library` loads functions without executing, handy for your own scripts
- **Good extension ideas**: wrap it in a WinForms / WPF GUI, emit check results as JSON for other tools, add backup and one-click restore of environment settings, plug in more IP-verification data sources
- **Before you edit**: keep CRLF line endings in batch files (pinned via `.gitattributes`); use typographic quotes or escaping for quotes inside PowerShell strings; mark UTC explicitly in clock math — the author hit all three traps
- Fork freely under MIT; if you build a better version, PRs and Issue shares are welcome

## License

MIT
