<#
    Helper actions of the RIS 5 installer (Setup\RIS5\RIS5.iss). Exit code 0 = success.
      -Action TestCertificate     -Thumbprint X                 certificate in LocalMachine\My with private key, valid now
      -Action GrantCertificateKey -Thumbprint X -Account A      read access to the private key for the service account
      -Action GrantLogonRight     -Account A                    "Log on as a service" (sc.exe does not grant it)
      -Action EventSource                                       Application log source "Recurring Integrations Scheduler 5"
      -Action StopService                                       stop RIS5 and wait (60 s)
      -Action WaitHealth          -Port P                       wait until http://localhost:P/health answers (90 s); prints the status
      -Action Find4x                                            RIS 4.x on this server: prints SCHEDULE=<Schedule.xml>, ACCOUNT=<service account>
                                                                (exit 2 when no schedule is found)
      -Action ReadSettings        [-Path appsettings.json]      current settings for a reconfigure: SETTINGS=1, ACCOUNT=, HTTPPORT=, HTTPSPORT=,
                                                                CERT=, ADMINS=, OPERATORS= (exit 2 when there is nothing to read)
      -Action MergeSettings       -Path <new.json> -Target <appsettings.json>
                                                                puts the setup's values (Urls, Ris.Https, Ris.Security.Roles.Admin/Operator) into
                                                                the existing settings; every other value stays
      -Action CreateCertificate   -Path <folder> [-Store S]    self-signed HTTPS certificate (FQDN, computer name, localhost) in S\My, trusted on
                                                                this computer (LocalMachine\Root), public part exported to <folder>\RIS5-https.cer;
                                                                a valid one made earlier is reused. Prints THUMBPRINT=, FQDN=, CER=, CREATED=0/1
      -Action CheckSignIn         [-Fix] [-PolicyKey K]         browser policy AuthServerAllowlist (Edge, Chrome; HKLM and HKCU): when it is set
                                                                without localhost the browser asks for a password on http://localhost. Prints
                                                                MISSING=<where>: <value> (exit 2); -Fix adds localhost and prints FIXED=<where>
#>
param(
    [Parameter(Mandatory)] [string] $Action,
    [string] $Thumbprint,
    [string] $Account,
    [int] $Port = 5080,
    [string] $Path,
    [string] $Target,
    [string] $Store = "LocalMachine",
    [switch] $Fix,
    [string] $PolicyKey = "SOFTWARE\Policies"
)

$ErrorActionPreference = "Stop"

# Setup started from PowerShell 7 passes its PSModulePath on (pwsh only fixes it when it starts powershell.exe itself), so
# Windows PowerShell would autoload the PS7 modules, fail, and e.g. have no Cert: drive. Use the Windows PowerShell paths only.
$env:PSModulePath = "$env:ProgramFiles\WindowsPowerShell\Modules;$env:windir\system32\WindowsPowerShell\v1.0\Modules"

# .NET store instead of the Cert: drive: does not depend on any PowerShell module.
function Get-Certificate([string] $thumb) {
    $normalized = ($thumb -replace '[^0-9A-Fa-f]', '').ToUpperInvariant()
    $store = [System.Security.Cryptography.X509Certificates.X509Store]::new("My", "LocalMachine")
    try {
        $store.Open("ReadOnly, OpenExistingOnly")
        $store.Certificates.Find("FindByThumbprint", $normalized, $false) | Select-Object -First 1
    }
    finally { $store.Close() }
}

try {
    switch ($Action) {
        "TestCertificate" {
            $certificate = Get-Certificate $Thumbprint
            if (-not $certificate) { Write-Output "Certificate not found in LocalMachine\My."; exit 2 }
            if (-not $certificate.HasPrivateKey) { Write-Output "Certificate has no private key."; exit 3 }
            if ($certificate.NotAfter -lt (Get-Date)) { Write-Output "Certificate expired on $($certificate.NotAfter)."; exit 4 }
            Write-Output "OK: $($certificate.Subject), valid until $($certificate.NotAfter.ToString("d"))"
            exit 0
        }
        "GrantCertificateKey" {
            $certificate = Get-Certificate $Thumbprint
            $key = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($certificate)
            if (-not $key) { $key = [System.Security.Cryptography.X509Certificates.ECDsaCertificateExtensions]::GetECDsaPrivateKey($certificate) }
            $name = if ($key -is [System.Security.Cryptography.RSACng] -or $key -is [System.Security.Cryptography.ECDsaCng]) { $key.Key.UniqueName } else { $key.CspKeyContainerInfo.UniqueKeyContainerName }
            $paths = @("$env:ProgramData\Microsoft\Crypto\Keys\$name", "$env:ProgramData\Microsoft\Crypto\RSA\MachineKeys\$name")
            $file = $paths | Where-Object { Test-Path $_ } | Select-Object -First 1
            if (-not $file) { Write-Output "Private key file not found."; exit 2 }
            & icacls.exe $file /grant "$($Account):R" | Out-Null
            exit $LASTEXITCODE
        }
        "GrantLogonRight" {
            Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Security.Principal;
public static class RisLsa {
    [StructLayout(LayoutKind.Sequential)] struct LSA_UNICODE_STRING { public ushort Length; public ushort MaximumLength; public IntPtr Buffer; }
    [StructLayout(LayoutKind.Sequential)] struct LSA_OBJECT_ATTRIBUTES { public int Length; public IntPtr RootDirectory; public IntPtr ObjectName; public uint Attributes; public IntPtr SecurityDescriptor; public IntPtr SecurityQualityOfService; }
    [DllImport("advapi32.dll")] static extern uint LsaOpenPolicy(IntPtr system, ref LSA_OBJECT_ATTRIBUTES attributes, uint access, out IntPtr handle);
    [DllImport("advapi32.dll")] static extern uint LsaAddAccountRights(IntPtr policy, byte[] sid, LSA_UNICODE_STRING[] rights, uint count);
    [DllImport("advapi32.dll")] static extern uint LsaClose(IntPtr handle);
    [DllImport("advapi32.dll")] static extern int LsaNtStatusToWinError(uint status);
    public static int Grant(string account, string right) {
        var sid = (SecurityIdentifier)new NTAccount(account).Translate(typeof(SecurityIdentifier));
        var bytes = new byte[sid.BinaryLength]; sid.GetBinaryForm(bytes, 0);
        var attributes = new LSA_OBJECT_ATTRIBUTES();
        IntPtr policy;
        var status = LsaOpenPolicy(IntPtr.Zero, ref attributes, 0x00000800 | 0x00000010, out policy);
        if (status != 0) return LsaNtStatusToWinError(status);
        var name = new LSA_UNICODE_STRING { Buffer = Marshal.StringToHGlobalUni(right), Length = (ushort)(right.Length * 2), MaximumLength = (ushort)((right.Length + 1) * 2) };
        try { return LsaNtStatusToWinError(LsaAddAccountRights(policy, bytes, new[] { name }, 1)); }
        finally { Marshal.FreeHGlobal(name.Buffer); LsaClose(policy); }
    }
}
"@
            $result = [RisLsa]::Grant($Account, "SeServiceLogonRight")
            if ($result -ne 0) { Write-Output "LsaAddAccountRights failed: $result"; exit 2 }
            exit 0
        }
        "EventSource" {
            # Own log "RIS5" under Applications and Services Logs (5.0.0-local.13 and older registered the source in Application).
            $source = "Recurring Integrations Scheduler 5"
            $logName = "RIS5"
            if ([System.Diagnostics.EventLog]::SourceExists($source) -and [System.Diagnostics.EventLog]::LogNameFromSourceName($source, ".") -ne $logName) {
                [System.Diagnostics.EventLog]::DeleteEventSource($source)
            }
            if (-not [System.Diagnostics.EventLog]::SourceExists($source)) {
                [System.Diagnostics.EventLog]::CreateEventSource([System.Diagnostics.EventSourceCreationData]::new($source, $logName))
            }
            # 20 MB, oldest entries overwritten: the log never fills up.
            $log = [System.Diagnostics.EventLog]::new($logName)
            $log.MaximumKilobytes = 20480
            $log.ModifyOverflowPolicy([System.Diagnostics.OverflowAction]::OverwriteAsNeeded, 0)
            exit 0
        }
        "StopService" {
            $service = Get-Service RIS5 -ErrorAction SilentlyContinue
            if ($service -and $service.Status -ne "Stopped") {
                Stop-Service RIS5 -Force -ErrorAction SilentlyContinue
                $service.WaitForStatus("Stopped", [TimeSpan]::FromSeconds(60))
            }
            exit 0
        }
        "WaitHealth" {
            $deadline = (Get-Date).AddSeconds(90)
            while ((Get-Date) -lt $deadline) {
                try {
                    $response = Invoke-WebRequest "http://localhost:$Port/health" -UseBasicParsing -TimeoutSec 5
                    Write-Output $response.Content
                    exit 0
                }
                catch {
                    if ($_.Exception.Response) { Write-Output "HTTP $([int]$_.Exception.Response.StatusCode)"; exit 0 }
                    Start-Sleep -Seconds 2
                }
            }
            Write-Output "No answer"
            exit 1
        }
        "Find4x" {
            # Where the 4.x service really reads its schedule: service -> folder -> quartz.plugin.xml.fileNames of its .exe.config
            # ("~/" = folder of the service). Default install folders when there is no service.
            $candidates = @()
            $service = Get-CimInstance Win32_Service -Filter "Name='RecurringIntegrationsScheduler'" -ErrorAction SilentlyContinue
            if ($service) {
                $exe = if ($service.PathName -match '^\s*"([^"]+)"') { $Matches[1] } else { ($service.PathName -split '\s+')[0] }
                $folder = Split-Path $exe -Parent
                Write-Output "ACCOUNT=$($service.StartName)"
                Write-Output "STATE=$($service.State)"
                $config = "$exe.config"
                if (Test-Path $config) {
                    $entry = ([xml](Get-Content $config -Raw)).SelectNodes("//add[@key='quartz.plugin.xml.fileNames']") | Select-Object -First 1
                    if ($entry) {
                        foreach ($name in ($entry.value -split ',')) {
                            $name = $name.Trim()
                            if ($name.StartsWith("~")) { $name = Join-Path $folder $name.TrimStart('~', '/', '\') }
                            elseif (-not [IO.Path]::IsPathRooted($name)) { $name = Join-Path $folder $name }
                            $candidates += $name
                        }
                    }
                }
                $candidates += Join-Path $folder "Schedule.xml"
            }
            $candidates += "${env:ProgramFiles(x86)}\Recurring Integrations Scheduler\Schedule.xml", "$env:ProgramFiles\Recurring Integrations Scheduler\Schedule.xml"
            $schedule = $candidates | Where-Object { $_ -and (Test-Path $_ -PathType Leaf) } | Select-Object -First 1
            if (-not $schedule) { Write-Output "No RIS 4.x schedule found."; exit 2 }
            Write-Output "SCHEDULE=$schedule"
            exit 0
        }
        "ReadSettings" {
            # The wizard starts from these values on /RECONFIGURE=1, so a change of one setting keeps the others.
            if (-not $Path) { $Path = Join-Path $env:ProgramData "RIS5\appsettings.json" }
            if (-not (Test-Path $Path)) { Write-Output "No settings file $Path."; exit 2 }
            $settings = [IO.File]::ReadAllText($Path) | ConvertFrom-Json
            Write-Output "SETTINGS=1"
            $service = Get-CimInstance Win32_Service -Filter "Name='RIS5'" -ErrorAction SilentlyContinue
            if ($service) { Write-Output "ACCOUNT=$($service.StartName)" }
            if ("$($settings.Urls)" -match 'localhost:(\d+)') { Write-Output "HTTPPORT=$($Matches[1])" }
            if ($settings.Ris.Https.Port) {
                Write-Output "HTTPSPORT=$($settings.Ris.Https.Port)"
                Write-Output "CERT=$($settings.Ris.Https.CertificateThumbprint)"
            }
            Write-Output ("ADMINS=" + (@($settings.Ris.Security.Roles.Admin) -join ';'))
            Write-Output ("OPERATORS=" + (@($settings.Ris.Security.Roles.Operator) -join ';'))
            exit 0
        }
        "MergeSettings" {
            function Set-Member($object, [string] $name, $value) {
                if ($object.PSObject.Properties[$name]) { $object.$name = $value }
                else { $object | Add-Member -NotePropertyName $name -NotePropertyValue $value }
            }
            function Get-Section($object, [string] $name) {
                if (-not ($object.PSObject.Properties[$name] -and $object.$name -is [System.Management.Automation.PSCustomObject])) {
                    Set-Member $object $name ([pscustomobject]@{})
                }
                return $object.$name
            }
            $new = [IO.File]::ReadAllText($Path) | ConvertFrom-Json
            # A file that does not parse (e.g. comments) fails here and the setup writes its own values instead (after a .bak).
            $current = [IO.File]::ReadAllText($Target) | ConvertFrom-Json
            if (-not $current) { $current = [pscustomobject]@{} }

            Set-Member $current "Urls" $new.Urls
            $ris = Get-Section $current "Ris"
            if ($new.Ris.Https) { Set-Member $ris "Https" $new.Ris.Https }
            elseif ($ris.PSObject.Properties["Https"]) { $ris.PSObject.Properties.Remove("Https") }
            $roles = Get-Section (Get-Section $ris "Security") "Roles"
            Set-Member $roles "Admin" ([object[]]@($new.Ris.Security.Roles.Admin | Where-Object { $_ }))
            Set-Member $roles "Operator" ([object[]]@($new.Ris.Security.Roles.Operator | Where-Object { $_ }))

            [IO.File]::WriteAllText($Target, ($current | ConvertTo-Json -Depth 32), [Text.UTF8Encoding]::new($false))
            exit 0
        }
        "CreateCertificate" {
            $friendlyName = "RIS5 HTTPS (self-signed)"
            $fqdn = $env:COMPUTERNAME
            try { $fqdn = [System.Net.Dns]::GetHostEntry($env:COMPUTERNAME).HostName } catch { }
            $names = @($fqdn, $env:COMPUTERNAME, "localhost") | Sort-Object -Unique
            $location = [System.Security.Cryptography.X509Certificates.StoreLocation]$Store

            # Reuse: a reconfigure must not leave a new certificate behind every time.
            $my = [System.Security.Cryptography.X509Certificates.X509Store]::new("My", $location)
            $my.Open("ReadOnly")
            $certificate = $my.Certificates | Where-Object {
                $candidate = $_
                $candidate.FriendlyName -eq $friendlyName -and $candidate.HasPrivateKey -and $candidate.NotAfter -gt (Get-Date).AddDays(30) -and
                @($names | Where-Object { $candidate.DnsNameList.Unicode -notcontains $_ }).Count -eq 0
            } | Sort-Object NotAfter -Descending | Select-Object -First 1
            $my.Close()

            $created = 0
            if (-not $certificate) {
                Import-Module PKI
                $certificate = New-SelfSignedCertificate -DnsName $names -CertStoreLocation "Cert:\$Store\My" -FriendlyName $friendlyName `
                    -NotAfter (Get-Date).AddYears(5) -KeyAlgorithm RSA -KeyLength 2048 -HashAlgorithm SHA256 -KeyExportPolicy NonExportable
                $created = 1
            }
            # Trusted on this computer, so https://localhost:<port> opens without a warning here. Other computers import the .cer.
            if ($location -eq [System.Security.Cryptography.X509Certificates.StoreLocation]::LocalMachine) {
                $root = [System.Security.Cryptography.X509Certificates.X509Store]::new("Root", "LocalMachine")
                $root.Open("ReadWrite")
                $root.Add([System.Security.Cryptography.X509Certificates.X509Certificate2]::new($certificate.RawData))
                $root.Close()
            }
            New-Item -ItemType Directory -Path $Path -Force | Out-Null
            $cer = Join-Path $Path "RIS5-https.cer"
            [IO.File]::WriteAllBytes($cer, $certificate.RawData)
            Write-Output "THUMBPRINT=$($certificate.Thumbprint)"
            Write-Output "FQDN=$fqdn"
            Write-Output "CER=$cer"
            Write-Output "CREATED=$created"
            exit 0
        }
        "CheckSignIn" {
            # Edge and Chrome sign in with the Windows account silently only to intranet-zone addresses (localhost included) -
            # unless AuthServerAllowlist is set: then only to the addresses on that list.
            $missing = 0
            foreach ($hive in @("HKLM", "HKCU")) {
                foreach ($browser in @("Microsoft\Edge", "Google\Chrome")) {
                    $key = "$($hive):\$PolicyKey\$browser"
                    $value = (Get-ItemProperty -Path $key -Name AuthServerAllowlist -ErrorAction SilentlyContinue).AuthServerAllowlist
                    if (-not $value) { continue }
                    $entries = @("$value" -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                    if ($entries -contains "localhost" -or $entries -contains "*") { continue }
                    if ($Fix) {
                        Set-ItemProperty -Path $key -Name AuthServerAllowlist -Value ((@($entries) + "localhost") -join ',')
                        Write-Output "FIXED=$key"
                    }
                    else {
                        Write-Output "MISSING=$($key): $value"
                        $missing++
                    }
                }
            }
            if ($missing) { exit 2 }
            exit 0
        }
        default { Write-Output "Unknown action $Action"; exit 9 }
    }
}
catch {
    Write-Output $_.Exception.Message
    exit 1
}
