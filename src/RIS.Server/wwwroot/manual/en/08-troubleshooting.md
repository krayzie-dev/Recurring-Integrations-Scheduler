# Troubleshooting

## Where to look

1. **Run details** – summary with the error code, metrics (Execution Id) and run log.
2. **The job's error folder** – next to the file there is a `.Status` report with the D365 message and the full response.
3. **Job log** – `%ProgramData%\RIS5\logs\jobs\<Group.Job>\`.
4. **D365** – *Data management → Job history* (search by Execution Id); for recurring data jobs *Manage recurring data jobs*.

## Common situations

| Symptom | Cause and fix |
|---|---|
| `RIS-AUTH-001` … `AADSTS7000215: Invalid client secret` | The *Secret ID* was pasted instead of the secret **value**, or the secret expired. Create a new secret, paste the *Value* column in the app registration (*App registrations*) and use **Test**. |
| After the import from 4.x the D365 instances report `AADSTS7000215` | RIS 4.x stored the secret in every job separately; versions up to 5.0.0-local.22 took the secret of the first job, which may have been an old one (secret renewed only in some jobs). On the 4.x server run as administrator: `"C:\Program Files\RIS5\cli\ris.exe" db import-4x "C:\Program Files (x86)\Recurring Integrations Scheduler\Schedule.xml" --secrets-only` – it tries the secrets of the 4.x client app registrations (`portable.config`) and of every job against Entra ID and sets the one that works in the app registration (same name or same client id); jobs are not changed. When the report says none was accepted, the secret has expired – create a new one. |
| `RIS-AUTH-001` … `AADSTS700016: Application … was not found` | Wrong client id or tenant in the app registration. |
| `RIS-HTTP-001` 401/403 calling D365 | The application is not registered in D365 (*Microsoft Entra ID applications*) or its user lacks data management or company permissions. |
| `RIS-IMP-001` … *exists and overwrite has not been specified* | The data project exists in D365 – turn on **Overwrite data project** in the job. |
| After a RIS import a D365 recurring data job loads data into wrong fields | The overwrite import changed the project mapping. Use separate data projects for RIS and for recurring jobs; importing a file with the full column set restores the mapping. |
| `RIS-IMP-004` | Package files do not match the project entities – the message lists missing entities and unknown files. Name the files after the entities. |
| `RIS-IMP-002` … *does not exist in D365* | Multi-company import: the company code from the file or folder name does not exist in D365. Fix the file/folder name and move the file from the error folder back to the input folder. |
| `RIS-IMP-003` | The data project does not exist (check the exact name) or has no enabled entities. |
| `RIS-EXP-001` | The export did not finish within the time limit (12 h by default). Check the execution in D365 by Execution Id and the batch server load. |
| `RIS-HTTP-002` (503, 504, DNS) | D365 temporarily unavailable (maintenance window) or a network/DNS problem on the server. Usually passes; report repeated DNS errors to the network administrators. |
| `RIS-SFTP-001` | SFTP server unreachable, wrong credentials or remote folder. Use **Test connection** in *SFTP servers*. |
| `RIS-CFG-003` / *Check access* fails for `\\server\…` | The service account has no access to the share – built-in accounts (LocalService) have no network access. Use a domain account or gMSA. |
| `RIS-CFG-001` at startup, "key not found" | `keys\` missing or different (e.g. database moved to another server) – set the secrets again. |
| "No access" page | Your account has no role. An Admin adds it (or its group) on the *Access* page; when nobody has the Admin role – `ris access add Admin "DOMAIN\account"` on the server. After being added to a new AD group, sign out of Windows and in again. On the server itself the Administrators group is not enough (UAC). |
| The browser asks for a user name and password | The browser does not send the Windows account to this address – see [The browser asks for a user name and password](#signin-prompt). |
| "Lost connection to the RIS server" dialog | The service was restarted (e.g. upgrade). The page reloads by itself once the service is up. |
| Installer: "Certificate not found in LocalMachine\My" | Thumbprint typed with spaces or from another store – the certificate must be in *Local Computer → Personal* and have a private key. |
| Event log entries appear in *Application* | After an upgrade Windows moves the source to the RIS5 log only after a computer restart. |
| Installer from PowerShell: `ParserError` at `/VERYSILENT` | Two commands pasted on one line; run them separately. |

## The browser asks for a user name and password {#signin-prompt}

RIS signs you in with your Windows account, but the **browser** decides whether to send it by itself or to show a sign-in dialog. Edge and Chrome send the account silently only to addresses in the *Local intranet* zone: `localhost` and short names (`http://server`). A full name with dots (`https://server.domain.local`) or an IP address ends in a sign-in dialog. Typing `DOMAIN\user` and the password works, but this can be set up once.

**First check that it is the browser.** On the computer with the browser, in a command prompt (address as in the browser):

```
powershell -NoProfile -Command "try { (Invoke-WebRequest http://localhost:5080/api/v1/jobs -UseDefaultCredentials -UseBasicParsing).StatusCode } catch { $_.Exception.Response.StatusCode.value__ }"
```

- `200` or `403` – Windows sign-in works (403 = account without a role in RIS); the browser settings are to blame – read on.
- `401` – Windows cannot sign in to the service: a local account instead of a domain one, a computer outside the domain, or NTLM blocked (Kerberos does not work for `localhost`, NTLM is needed).

**The `AuthServerAllowlist` policy.** Check whether it is set:

```
reg query "HKLM\SOFTWARE\Policies\Microsoft\Edge" /v AuthServerAllowlist
```

This policy **replaces** the intranet zone rule: when it is set (by GPO or by hand), the browser signs in silently *only* to the addresses on the list – `localhost` has to be on it too. Set the full list of RIS addresses, separated by commas (command prompt as administrator):

```
reg add "HKLM\SOFTWARE\Policies\Microsoft\Edge" /v AuthServerAllowlist /t REG_SZ /d "localhost,server.domain.local" /f
```

Or delete a wrong entry to go back to the intranet zone rule: `reg delete "HKLM\SOFTWARE\Policies\Microsoft\Edge" /v AuthServerAllowlist /f`.

Then close **all** browser windows (including one running in the background), open `edge://policy`, click *Reload policies* and check the value. Chrome has the same policy in `HKLM\SOFTWARE\Policies\Google\Chrome`.

- An entry in `HKLM` applies to **all users** of the computer; an entry in `HKCU` only to the current user.
- If the policy comes from a domain GPO, a manual change is overwritten at the next policy refresh – ask the AD administrators to add the RIS address in the GPO (*Microsoft Edge → HTTP authentication*).
- Without policies: add the address in *Internet Options* (`inetcpl.cpl`) → *Security → Local intranet → Sites → Advanced*. On Windows Server, *IE Enhanced Security Configuration* changes the zones – the `AuthServerAllowlist` policy works regardless of it.
- Firefox: in `about:config` add the address to `network.negotiate-auth.trusted-uris` and `network.automatic-ntlm-auth.trusted-uris`.

## Error codes

Every error starts with a code, e.g. `[RIS-EXP-001]`. The same code is in the run summary, in the log and (as the event id) in the event log.

| Code | Meaning | What to do |
|---|---|---|
| RIS-CFG-001 | Invalid configuration | The message lists the invalid settings (`ris validate`). |
| RIS-CFG-002 | The job refers to a missing D365 instance | Add the instance or fix the job. |
| RIS-CFG-003 | Folder missing or not accessible | Check the path and the service account permissions. |
| RIS-CFG-004 | Package template missing or invalid | Check the template path; export a new template from D365 or use the generated envelope. |
| RIS-AUTH-001 | Entra ID sign-in failed | Tenant, client id, secret/certificate (expiry); AADSTS code in the message. |
| RIS-HTTP-001 | D365 rejected the request (4xx) | The D365 reason is in the message (project, permissions, company). |
| RIS-HTTP-002 | Transient problem (5xx, timeout, network) | Usually passes; if repeated check network/DNS. |
| RIS-HTTP-003 | Unexpected D365 response | The response is in the log; report it if it repeats. |
| RIS-EXP-001…004 | Export: timeout / failed in D365 / no package / download | Check the execution in D365 by Execution Id; for 004 – access to Azure Blob. |
| RIS-IMP-001…004 | Import: request rejected / missing company / missing project / files don't match entities | See the table above. |
| RIS-UPL-001 | Upload to the queue failed | The error report is next to the file in the error folder. |
| RIS-DWN-001/002 | Download / acknowledge failed | Check the recurring data job (activity ID) in D365; the message returns to the queue. |
| RIS-MON-001/002 | Import/processing did not finish in time / finished with errors | File in *ProcessingErrors* with error keys and a `.url` link to D365. |
| RIS-MON-003 | D365 does not know the execution of a status file (history cleaned up, environment refreshed, file left over from 4.x or from another environment) | The file goes to *ProcessingErrors* once and is not checked again; import it again if it is still needed. |
| RIS-FS-001/002 | File locked / file operation failed | A locked file waits for the next run. |
| RIS-SFTP-001 | SFTP error | Server, credentials, remote folder. |
| RIS-GEN-001/002 | Unexpected error / unknown D365 status | Details in the log – report it. |
