# RIS 5 server – operations

## Install

Run `RIS5-Setup-<version>.exe` as Administrator (from the GitHub release or the CI artefact). The wizard (English/Polish):

1. **Service account:** LocalSystem, LocalService (default), NetworkService, or a domain account / gMSA (`DOMAIN\svc-ris$`).
   Network shares (UNC paths) need a domain account or gMSA. The password is checked; the account gets "Log on as a service".
2. **Access:** local HTTP port (default 5080, localhost only); optional HTTPS port for remote access (e.g. 5443) with the
   thumbprint of a certificate in `LocalMachine\My` (checked: exists, private key, not expired; the service account gets
   read access to the key; a firewall rule "RIS5 HTTPS" is added); administrators and operators (groups/users separated by
   `;`, SIDs allowed; default `S-1-5-32-544` = local Administrators on any Windows language, plus the installing user).
   On the server itself the Administrators group does not count: UAC gives the browser a filtered token, so local admins
   need their account listed by name (the installer adds the installing user).
3. **Import from 4.x** (only on a new installation where RIS 4.x is found): the schedule is located through the 4.x service
   (`RecurringIntegrationsScheduler` -> its folder -> `quartz.plugin.xml.fileNames` in the `.exe.config`, `~/` = service
   folder), with the default install folders as fallback. `ris db import-4x --paused` converts it in memory and imports all
   jobs **paused**, together with the 4.x secrets: they are decrypted on this server (DPAPI LocalMachine) and stored
   encrypted by RIS 5, never written to a file. Report: `%ProgramData%\RIS5\import-4x\import.log` (warnings, secrets that
   could not be taken over) and `jobs.json` (without secrets). The account page preselects the account of the 4.x service
   (it has access to the integration folders); silent installs with a domain account still need `/ACCOUNT` + `/PASSWORD`.

The installer then writes the machine settings to `%ProgramData%\RIS5\appsettings.json`, grants the service account Modify
on `%ProgramData%\RIS5`, creates the Event Log source, installs the service `RIS5` (delayed automatic start, restarts after
failures), starts it and checks `/health`; the last page shows the result and the UI address.

| Location | Content |
|---|---|
| `%ProgramFiles%\RIS5` | Program (self-contained, no .NET install needed), `cli\ris.exe` (optionally in PATH) |
| `%ProgramData%\RIS5\appsettings.json` | Machine settings from the wizard (kept on upgrade; edit and restart the service to change) |
| `%ProgramData%\RIS5` | Databases, keys, logs, backups (see below) |

### Silent install

```
RIS5-Setup-5.0.0.exe /VERYSILENT /SUPPRESSMSGBOXES /LOG=C:\Temp\ris5-setup.log ^
  /ACCOUNT="CONTOSO\svc-ris$" /HTTPPORT=5080 /HTTPSPORT=5443 /CERT=<thumbprint> ^
  /ADMINS="CONTOSO\RIS-Admins" /OPERATORS="CONTOSO\RIS-Operators" /IMPORT4X=0 /TASKS="cliPath"
```

`/ACCOUNT`: `LocalSystem`, `LocalService`, `NetworkService`, `DOMAIN\user` (+ `/PASSWORD=`), `DOMAIN\gmsa$`.
Validation errors (account, port, certificate) end a silent install with an error; the message is in the `/LOG` file.
From PowerShell run the setup with `& .\RIS5-Setup-….exe …` on its own line and quote arguments containing `;`
(`"/ADMINS=S-1-5-32-544;CONTOSO\user"`).

### HTTPS (remote access)

Use a certificate from the company CA with the server name (and its FQDN) in the subject alternative names, imported with
its private key into `LocalMachine\My`. For a test leave the thumbprint empty (or `/CERT=SELFSIGNED`): the setup (helper
`CreateCertificate`) makes a self-signed certificate for the FQDN, the computer name and `localhost` (5 years, RSA 2048,
non-exportable key, friendly name "RIS5 HTTPS (self-signed)", reused on later runs), adds it to `LocalMachine\Root` of this
server and exports the public part to `%ProgramData%\RIS5\https\RIS5-https.cer` for the clients. On an existing install:

```powershell
& .\RIS5-Setup-5.0.0.exe /VERYSILENT /SUPPRESSMSGBOXES /RECONFIGURE=1 /LOG=C:\Temp\ris5-https.log /HTTPSPORT=5443
```

Check: `https://<server>:5443/health` answers `Healthy`, `netsh advfirewall firewall show rule name="RIS5 HTTPS"` shows the
rule, and the UI at `https://<server>:5443/` signs you in with Windows authentication. HTTP stays on localhost only. When a
CA certificate is renewed run the setup again (wizard, or `/RECONFIGURE=1 "/CERT=<new thumbprint>"`); the service gets read
access to the new key.

At the end the setup checks the browser policy `AuthServerAllowlist` (Edge, Chrome; HKLM and HKCU): set without `localhost`
it makes the browser ask for a password on `http://localhost`. The wizard asks to add `localhost`; silently `/ADDLOCALHOST=1`
adds it, otherwise it is only reported.

### Domain account / gMSA

Needed when jobs read or write network shares (UNC): the built-in accounts access the network as the computer account or
anonymously. The installer grants "Log on as a service" and Modify on `%ProgramData%\RIS5`; access to the shares themselves
(share and NTFS permissions) must be granted by the file server admins.

- **gMSA** (recommended, no password to manage): the AD admins create it and allow this server to retrieve the password;
  on the server `Install-ADServiceAccount svc-ris$` and `Test-ADServiceAccount svc-ris$` (must return `True`), then
  `/ACCOUNT="CONTOSO\svc-ris$"` (no password; in the wizard leave the password empty).
- **Domain user:** enter it in the wizard (the password is checked with a network logon). In a silent install
  `/ACCOUNT="CONTOSO\svc-ris" /PASSWORD=…` – the password ends up in the command history, so prefer the wizard.
- **After the install:** open a job in the UI and use "Check access" next to its folders – the check runs as the service account
  and reports the account name.

### Installation tests

| Scenario | Version | Result (27.10.2026) |
|---|---|---|
| First install (LocalService, localhost HTTP) | 5.0.0-local.2 | Passed |
| Upgrade with `/RECONFIGURE=1` (roles, Event Log source) | 5.0.0-local.3 | Passed |
| Upgrade (service stopped cleanly, databases backed up, settings kept) | 5.0.0-local.4 | Passed |
| Uninstall and reinstall (jobs, history, settings and roles kept) | 5.0.0-local.5 | Passed |
| HTTPS with a certificate from `LocalMachine\My` (TLS 1.3, firewall rule, key access for LocalService, Windows sign-in over HTTPS) | 5.0.0-local.6 | Passed |
| Upgrade with the wizard on a running install without HTTPS: current settings shown, HTTPS turned on with a self-signed certificate made by the setup (30.11.2026) | 5.0.0-local.34 | Passed |
| Domain account / gMSA | – | Not tested yet: do it on the target server |

### Upgrade

Run the new setup. It stops the service (running jobs are interrupted within seconds; their D365 execution ids are logged),
copies `ris.db` and `quartz.db` to `backup\before-upgrade-<time>`, replaces the program, keeps the settings and the service
account and starts the service again (database schema updates run on start, with their own backup).

Settings on an upgrade: the wizard shows the account and access pages filled with the current values (helper
`ReadSettings`: service account from the SCM, ports, certificate and roles from `appsettings.json`), so one change keeps the
rest; an unchanged domain account needs no password (`sc config` without `password=` keeps the stored one). A silent upgrade
keeps the settings unless `/RECONFIGURE=1` is given, and then parameters not given keep their current values. The settings
file is updated in place (helper `MergeSettings`: only `Urls`, `Ris:Https` and `Ris:Security:Roles:Admin/Operator`; other
roles and hand-made entries stay); the previous file is kept as `.bak`. A file that does not parse (e.g. comments) is
written again with the setup values only, and the finish page says so.

### Uninstall

Apps & features → Recurring Integrations Scheduler 5. The service and the firewall rule are removed. Data in
`%ProgramData%\RIS5` stays unless you confirm its removal (silent uninstall never removes data).

### Development / test installation without the installer

`scripts\install-service.ps1` publishes from the repository and installs the service (see the script help).

### Parallel run with 4.x

Import the 4.x jobs paused (installer option or `ris db import-4x Schedule.xml --paused` on the 4.x server), set the secrets that
could not be taken over, run single jobs with
"Run now" against a test environment and compare the results, then pause the 4.x jobs and resume the RIS 5 jobs (bulk
resume in the Jobs page).

## Restart and missed runs

- Triggers live in `quartz.db`. On start the service compares each job definition with the hash stored in the scheduler
  and replaces the job only when the definition changed. An unchanged job keeps its trigger, so a run planned while the
  service was stopped is detected as missed:
  - `missedRuns: RunOnce` (default) – one catch-up run right after start, then the normal rhythm;
  - `missedRuns: Skip` – no catch-up, next run at the next planned time.
- A restart never shifts the rhythm: it is `startAt` + `interval` (or cron) in `timeZone`.
- Operator pause (API) survives restarts and definition changes. `schedule.paused` in the configuration applies when the
  job is created or its definition changes.
- Service stop interrupts running jobs within seconds. An interrupted export keeps running in D365; its execution id is in
  the log (Warning). It is not repeated automatically (a repeated export could duplicate data).

## Data retention

What RIS keeps and for how long is shown on **Data maintenance** (`/maintenance`, Admin) together with sizes, the oldest
item, the last cleanup and a "Clean up now" button. Settings (`%ProgramData%\RIS5\appsettings.json`, restart the service):

| Setting (`Ris:Retention`) | Default | Meaning |
|---|---|---|
| `RunHistoryDays` / `FailedRunHistoryDays` | 30 / 90 | Run history (quartz.db: summary, metrics, captured log). Trimmed by the scheduler itself, when written, when read and on a timer. |
| `MaxRunsPerJob` / `MaxRuns` | 1000 / 200000 | Newest runs kept per job (failures not counted) / in total |
| `RunLogKilobytes` | 64 | Captured log per run (oldest lines dropped first) |
| `AuditDays` | 365 | Configuration changes; the newest entry always stays |
| `UpgradeBackupsToKeep` / `SettingsBackupsToKeep` | 5 / 5 | `backup\before-upgrade-*` (setup) / `appsettings.json.*.bak` (setup reconfiguration) |
| `CleanupAt` | 03:30 | Daily cleanup (also 10 min after start): audit, log files older than `Ris:LogRetentionDays` (30), empty log folders of deleted jobs, old backups; ris.db is compacted after a large purge |

Up to 5.0.0-local.13 the run history used the Quartz defaults: 24 h and 2000 runs.

## Backup

Back up the whole data directory, at least `ris.db`, `quartz.db` and `keys\`. Without `keys\` stored secrets cannot be
decrypted (`RIS-CFG-001`); set them again with `ris db set-secret`.

Consistent copy while the service runs (SQLite online copy):

```powershell
sqlite3 "$env:ProgramData\RIS5\ris.db" ".backup 'D:\Backup\ris.db'"      # or stop the service and copy the files
```

The service copies `ris.db` to `backup\` before every schema migration and `quartz.db` before a Quartz version change.

Configuration without secrets (for version control or another environment): `ris db export -o jobs.json`.

## Restore

1. Stop the service.
2. Replace `ris.db`, `quartz.db` and `keys\` in the data directory.
3. Start the service. Missed runs during the outage are handled by `missedRuns`.

## Move to another server

Secret keys are protected by DPAPI of the machine by default and cannot be read on another server. Either:

- **Certificate** (recommended for servers that may be rebuilt): import the same certificate (with private key) to
  `LocalMachine\My` on both servers, set `Ris:Data:KeyCertificateThumbprint` *before* storing secrets (or set the secrets
  again after switching), then copy the data directory; or
- **Export and set secrets again:** `ris db export -o jobs.json` on the old server, `ris db import jobs.json` and
  `ris db set-secret …` on the new one. Execution history stays on the old server.

## Monitoring

- `GET /health` – `Healthy` / `Degraded` / `Unhealthy`: scheduler running, databases and data directory available, and every
  job in `Ris:Health:RequiredJobs` succeeded within its limit.
- Windows Event Log: own log **RIS5** (Event Viewer → Applications and Services Logs → RIS5; 20 MB, oldest entries
  overwritten), source "Recurring Integrations Scheduler 5". Warnings and errors (`Ris:EventLogMinimumLevel`, default
  Warning) plus service start/stop. Stable event ids for monitoring:

  | Id | Meaning |
  |---|---|
  | 1000 / 1001 | Service started (version, account, addresses) / stopping |
  | 2000 | Job run failed or partly failed (summary with metrics) |
  | 10000 + 100 × category + number | Error with a RIS code: categories CFG=1, AUTH=2, HTTP=3, EXP=4, IMP=5, UPL=6, DWN=7, MON=8, FS=9, SFTP=10, GEN=11 – e.g. RIS-HTTP-001 = 10301, RIS-IMP-004 = 10504 |
  | 3000 / 4000 | Other warnings / errors |

  Versions up to 5.0.0-local.13 wrote to the Application log; the setup moves the source to RIS5. Windows applies the
  move (and the 20 MB size) after the next restart of the computer; until then the entries, already with the new ids,
  still appear in Application.
- `GET /api/v1/jobs`: `consecutiveFailures` and `lastResult` per job.

## Troubleshooting

| Symptom | Check |
|---|---|
| Job fails with `RIS-AUTH-001` "Secret … is not set" | `ris db set-secret app-registration <name>` (or `connection <instance>`) |
| `RIS-CFG-001` on start or when reading configuration | `keys\` missing or from another machine/certificate |
| 401 in the browser / curl | Windows authentication: use `--negotiate -u :`; the user needs a role in `Ris:Security:Roles` (403 otherwise) |
| Changes from `ris db import` not visible | Wait `Ris:ConfigurationPollInterval` (30 s) or restart the service |
| Logs of one run | `GET /api/v1/runs/{runId}` or `logs\jobs\<Group.Name>\` filtered by `RunId` |
| Setup: "Certificate not found in LocalMachine\My" for an existing certificate | Setup 5.0.0-local.5 and older, started from PowerShell 7 – use a newer setup (or start it from Explorer / Windows PowerShell) |
| Setup: PowerShell `ParserError` at `/VERYSILENT` | Two commands pasted on one line; run `$c = …` and `& .\RIS5-Setup…` separately |
| Service does not start after enabling HTTPS, `RIS-CFG-001` in the Event Log | Certificate missing, without private key, or the service account cannot read the key – run the setup with `/RECONFIGURE=1` and a valid thumbprint |
