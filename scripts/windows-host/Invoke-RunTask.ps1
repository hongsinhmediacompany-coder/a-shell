<#
.SYNOPSIS
  Unified Windows-host CLI: Local run-task, Phone G8 relay, or local HostRun /run.

.DESCRIPTION
  Single entry for host terminal parity (PR4):

  - Local   — run demo/json-demo/secrets-smoke/health/sh on this Windows machine
  - Phone   — map the same task names to a-Shell via scripts/windows-relay/Invoke-AShellRelay.ps1
  - HostRun — map tasks / raw sh to the local POST /run listener via Invoke-HostRun.ps1
              (start the listener first with Start-HostRelay.ps1)

  Shared flags across remote targets: -HostAddress, -Port, -Token, -Cwd, -Raw, -Command.
  Phone: -CertPath, -ClientCert, -ClientKey (a-Shell mutualTLS; token still required).
  HostRun: -UseInvokeWebRequest; optional -UseHttps / -ClientCert / -ClientKey / -CertPath
  when a TLS terminator fronts the local listener (token still required).

  JSON tasks emit one stdout line starting with '{' (stderr discarded for
  json-demo / secrets-smoke), matching scripts/bootstrap/run-task.sh.

.PARAMETER Task
  Task name: demo | json-demo | secrets-smoke | health | sh

.PARAMETER Target
  Local (default), Phone (G8 relay), or HostRun (local /run listener). Alias: Host.

.PARAMETER Command
  Extra args for task sh, or remaining task argv. Same name as Invoke-HostRun /
  Invoke-AShellRelay (-Command).

.PARAMETER HostAddress
  Phone: required (iPhone LAN IP).
  HostRun: defaults to 127.0.0.1.

.PARAMETER Port
  0 = auto (Phone 8765, HostRun 8767). Explicit values always win.

.PARAMETER CertPath
  Phone: path to .relay-cert.pem. HostRun+HTTPS: optional curl --cacert.

.PARAMETER Token
  X-Token. Falls back to $env:RELAY_TOKEN; HostRun also tries $env:HOST_RELAY_TOKEN.

.PARAMETER Cwd
  Optional X-Cwd for Phone / HostRun.

.PARAMETER ClientCert
  Optional mTLS client cert PEM (Phone, or HostRun with -UseHttps).

.PARAMETER ClientKey
  Optional mTLS client key PEM (Phone, or HostRun with -UseHttps).

.PARAMETER Raw
  For Phone / HostRun: print raw relay JSON instead of formatting.

.PARAMETER UseInvokeWebRequest
  HostRun: prefer Invoke-WebRequest over curl.exe (not with client certs).

.PARAMETER UseHttps
  HostRun: use https:// (TLS terminator / optional HostRelay HTTPS).

.PARAMETER SkipProfile
  Do not auto-load host.profile.ps1 before Local tasks.

.EXAMPLE
  .\Invoke-RunTask.ps1 json-demo

.EXAMPLE
  .\Invoke-RunTask.ps1 sh 'echo hello'

.EXAMPLE
  .\Invoke-RunTask.ps1 -Target Phone -HostAddress 192.168.1.20 demo

.EXAMPLE
  # Terminal A: .\Start-HostRelay.ps1
  # Terminal B:
  .\Invoke-RunTask.ps1 -Target HostRun sh 'echo hello'
  .\Invoke-RunTask.ps1 -Target HostRun demo
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet("demo", "json-demo", "echo-json", "secrets-smoke", "health", "sh", "shell")]
    [string]$Task = "demo",

    [Parameter(Position = 1, ValueFromRemainingArguments = $true)]
    [Alias("CommandLine")]
    [string[]]$Command = @(),

    [ValidateSet("Local", "Phone", "HostRun", "Host")]
    [string]$Target = "Local",

    [string]$HostAddress = "",

    [ValidateRange(0, 65535)]
    [int]$Port = 0,

    [string]$CertPath = "",

    [string]$Token = "",

    [string]$Cwd,

    [string]$ClientCert,

    [string]$ClientKey,

    [switch]$Raw,

    [switch]$UseInvokeWebRequest,

    [switch]$UseHttps,

    [switch]$SkipProfile
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$root = $PSScriptRoot
$relayInvoke = Join-Path (Split-Path $root -Parent) "windows-relay\Invoke-AShellRelay.ps1"
$hostRunInvoke = Join-Path $root "Invoke-HostRun.ps1"

if ($Target -eq "Host") { $Target = "HostRun" }

function Resolve-SharedToken {
    if (-not [string]::IsNullOrWhiteSpace($Token)) { return $Token.Trim() }
    if ($Target -eq "HostRun" -and -not [string]::IsNullOrWhiteSpace($env:HOST_RELAY_TOKEN)) {
        return $env:HOST_RELAY_TOKEN.Trim()
    }
    if (-not [string]::IsNullOrWhiteSpace($env:RELAY_TOKEN)) {
        return $env:RELAY_TOKEN.Trim()
    }
    return ""
}

function Resolve-TargetPort {
    if ($Port -ne 0) { return $Port }
    switch ($Target) {
        "HostRun" { return 8767 }
        "Phone" { return 8765 }
        default { return 8765 }
    }
}

function Resolve-TargetHostAddress {
    if (-not [string]::IsNullOrWhiteSpace($HostAddress)) {
        return $HostAddress.Trim()
    }
    if ($Target -eq "HostRun") {
        return "127.0.0.1"
    }
    return ""
}

function Import-HostProfileIfNeeded {
    if ($SkipProfile) { return }
    $profilePs1 = Join-Path $root "host.profile.ps1"
    if (Test-Path -LiteralPath $profilePs1) {
        . $profilePs1
    }
}

function Get-CommandText {
    if ($null -eq $Command -or $Command.Count -eq 0) {
        return ""
    }
    return ($Command -join " ").Trim()
}

function Invoke-PhoneRelay {
    param([Parameter(Mandatory = $true)][string]$RelayCommand)

    if (-not (Test-Path -LiteralPath $relayInvoke)) {
        throw "Invoke-AShellRelay.ps1 not found at $relayInvoke"
    }
    $addr = Resolve-TargetHostAddress
    if ([string]::IsNullOrWhiteSpace($addr)) {
        throw "Phone target requires -HostAddress (iPhone LAN IP)."
    }
    $resolvedToken = Resolve-SharedToken
    if ([string]::IsNullOrWhiteSpace($resolvedToken)) {
        throw "Token missing. Pass -Token or set RELAY_TOKEN."
    }
    $resolvedPort = Resolve-TargetPort
    $resolvedCert = $CertPath
    if ([string]::IsNullOrWhiteSpace($resolvedCert)) {
        $resolvedCert = Join-Path (Split-Path $relayInvoke -Parent) ".relay-cert.pem"
        if (-not (Test-Path -LiteralPath $resolvedCert)) {
            $resolvedCert = ".\.relay-cert.pem"
        }
    }

    $splat = @{
        Command     = $RelayCommand
        HostAddress = $addr
        Port        = $resolvedPort
        CertPath    = $resolvedCert
        Token       = $resolvedToken
    }
    if ($Cwd) { $splat.Cwd = $Cwd }
    if ($ClientCert) { $splat.ClientCert = $ClientCert }
    if ($ClientKey) { $splat.ClientKey = $ClientKey }
    if ($Raw) { $splat.Raw = $true }

    & $relayInvoke @splat
    exit $LASTEXITCODE
}

function Invoke-LocalHostRun {
    param([Parameter(Mandatory = $true)][string]$RunCommand)

    if (-not (Test-Path -LiteralPath $hostRunInvoke)) {
        throw "Invoke-HostRun.ps1 not found at $hostRunInvoke. Is Start-HostRelay.ps1 available?"
    }
    $addr = Resolve-TargetHostAddress
    $resolvedToken = Resolve-SharedToken
    if ([string]::IsNullOrWhiteSpace($resolvedToken)) {
        throw "Token missing. Pass -Token or set HOST_RELAY_TOKEN / RELAY_TOKEN (printed by Start-HostRelay.ps1)."
    }
    $resolvedPort = Resolve-TargetPort

    $splat = @{
        Command     = $RunCommand
        HostAddress = $addr
        Port        = $resolvedPort
        Token       = $resolvedToken
    }
    if ($Cwd) { $splat.Cwd = $Cwd }
    if ($Raw) { $splat.Raw = $true }
    if ($UseInvokeWebRequest) { $splat.UseInvokeWebRequest = $true }
    if ($UseHttps) { $splat.UseHttps = $true }
    if ($CertPath) { $splat.CertPath = $CertPath }
    if ($ClientCert) { $splat.ClientCert = $ClientCert }
    if ($ClientKey) { $splat.ClientKey = $ClientKey }

    & $hostRunInvoke @splat
    exit $LASTEXITCODE
}

function Get-PhoneTaskCommand {
    param([string]$Name, [string]$Extra)

    switch ($Name) {
        "demo" { return "run-task demo" }
        "json-demo" { return "run-task json-demo" }
        "echo-json" { return "run-task json-demo" }
        "secrets-smoke" { return "run-task secrets-smoke" }
        "health" { return "run-task health" }
        { $_ -in @("sh", "shell") } {
            if ([string]::IsNullOrWhiteSpace($Extra)) {
                throw "Phone sh requires a command, e.g. -Target Phone … sh 'echo hello'"
            }
            # Prefer bootstrap run-task when present; fall back to sh -c.
            $escaped = $Extra -replace "'", "'\''"
            return "run-task sh '$escaped'"
        }
        default { throw "Unknown task for Phone: $Name" }
    }
}

function Get-HostRunTaskCommand {
    param([string]$Name, [string]$Extra)

    switch ($Name) {
        { $_ -in @("sh", "shell") } {
            if ([string]::IsNullOrWhiteSpace($Extra)) {
                throw "HostRun sh requires a command, e.g. -Target HostRun sh 'echo hello'"
            }
            return $Extra
        }
        "demo" {
            # Reuse Local task implementation through the /run listener (cmd.exe /c body).
            $scriptPath = Join-Path $root "Invoke-RunTask.ps1"
            return ('powershell.exe -NoProfile -ExecutionPolicy Bypass -File "{0}" -Target Local demo' -f $scriptPath)
        }
        { $_ -in @("json-demo", "echo-json") } {
            $scriptPath = Join-Path $root "Invoke-RunTask.ps1"
            return ('powershell.exe -NoProfile -ExecutionPolicy Bypass -File "{0}" -Target Local json-demo' -f $scriptPath)
        }
        "secrets-smoke" {
            $scriptPath = Join-Path $root "Invoke-RunTask.ps1"
            return ('powershell.exe -NoProfile -ExecutionPolicy Bypass -File "{0}" -Target Local secrets-smoke' -f $scriptPath)
        }
        "health" {
            $scriptPath = Join-Path $root "Invoke-RunTask.ps1"
            return ('powershell.exe -NoProfile -ExecutionPolicy Bypass -File "{0}" -Target Local health' -f $scriptPath)
        }
        default { throw "Unknown task for HostRun: $Name" }
    }
}

function Invoke-LocalTask {
    param([string]$Name)

    Import-HostProfileIfNeeded
    $extra = Get-CommandText
    # Exit code via script scope — do not `return` codes through the pipeline
    # (that would capture Write-Output and hide task stdout).
    $script:TaskExitCode = 0

    switch ($Name) {
        "demo" {
            Write-Output "a-Shell windows-host demo OK"
        }
        { $_ -in @("json-demo", "echo-json") } {
            $payload = [ordered]@{
                ok     = $true
                task   = "json-demo"
                source = "windows-host"
                ts     = (Get-Date).ToUniversalTime().ToString("o")
                ps     = $PSVersionTable.PSVersion.ToString()
                home   = $HOME
            }
            if ($extra) {
                $payload["argv"] = @($Command)
            }
            Write-Output ($payload | ConvertTo-Json -Compress -Depth 8)
        }
        "secrets-smoke" {
            $known = @(
                "TELEGRAM_TOKEN",
                "OPENAI_API_KEY",
                "GITHUB_TOKEN",
                "RELAY_TOKEN",
                "HOST_RELAY_TOKEN"
            )
            $keyMap = [ordered]@{}
            foreach ($k in $known) {
                $val = [Environment]::GetEnvironmentVariable($k)
                $keyMap[$k] = -not [string]::IsNullOrWhiteSpace($val)
            }
            $any = @($keyMap.Values | Where-Object { $_ }).Count -gt 0
            $payload = [ordered]@{
                ok                = $true
                task              = "secrets-smoke"
                keys              = $keyMap
                any_present       = $any
                secrets_file_hint = "scripts/windows-host/secrets.env (gitignored; never commit values)"
            }
            Write-Output ($payload | ConvertTo-Json -Compress -Depth 8)
        }
        "health" {
            Write-Output "=== windows-host healthcheck ==="
            Write-Output ("HOME={0}" -f $HOME)
            Write-Output ("ROOT={0}" -f $root)
            $healthFail = 0

            if (Get-Command powershell.exe -ErrorAction SilentlyContinue) {
                Write-Output "OK   powershell"
            } else {
                Write-Output "MISS powershell"
                $healthFail = 1
            }
            if (Get-Command curl.exe -ErrorAction SilentlyContinue) {
                Write-Output "OK   curl.exe"
            } else {
                Write-Output "MISS curl.exe"
                $healthFail = 1
            }
            if (Get-Command git.exe -ErrorAction SilentlyContinue) {
                Write-Output "OK   git"
            } else {
                Write-Output "INFO git not on PATH"
            }
            if ((Get-Command python.exe -ErrorAction SilentlyContinue) -or (Get-Command python3.exe -ErrorAction SilentlyContinue)) {
                Write-Output "OK   python"
            } else {
                Write-Output "INFO python not on PATH (optional for Local json helpers)"
            }
            $profilePs1 = Join-Path $root "host.profile.ps1"
            if (Test-Path -LiteralPath $profilePs1) {
                Write-Output "OK   host.profile.ps1"
            } else {
                Write-Output "MISS host.profile.ps1"
                $healthFail = 1
            }
            $example = Join-Path $root "secrets.env.example"
            if (Test-Path -LiteralPath $example) {
                Write-Output "OK   secrets.env.example"
            } else {
                Write-Output "INFO secrets.env.example missing"
            }
            $secrets = Join-Path $root "secrets.env"
            if (Test-Path -LiteralPath $secrets) {
                Write-Output "OK   secrets.env present"
            } else {
                Write-Output "INFO secrets.env not created yet (optional)"
            }
            $relay = Join-Path (Split-Path $root -Parent) "windows-relay\Invoke-AShellRelay.ps1"
            if (Test-Path -LiteralPath $relay) {
                Write-Output "OK   windows-relay Invoke-AShellRelay.ps1"
            } else {
                Write-Output "INFO windows-relay missing (Phone target)"
            }
            if (Test-Path -LiteralPath $hostRunInvoke) {
                Write-Output "OK   Invoke-HostRun.ps1"
            } else {
                Write-Output "MISS Invoke-HostRun.ps1"
                $healthFail = 1
            }
            $startRelay = Join-Path $root "Start-HostRelay.ps1"
            if (Test-Path -LiteralPath $startRelay) {
                Write-Output "OK   Start-HostRelay.ps1"
            } else {
                Write-Output "MISS Start-HostRelay.ps1"
                $healthFail = 1
            }

            if ($healthFail -eq 0) {
                Write-Output "READY windows-host"
            } else {
                Write-Output "NOT READY windows-host"
                $script:TaskExitCode = 1
            }
        }
        { $_ -in @("sh", "shell") } {
            if ([string]::IsNullOrWhiteSpace($extra)) {
                Write-Output (@{ ok = $false; error = "empty command" } | ConvertTo-Json -Compress)
                $script:TaskExitCode = 2
                return
            }
            # Run via cmd.exe /c for a simple sh-like string.
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = "cmd.exe"
            $psi.Arguments = "/c $extra"
            $psi.RedirectStandardOutput = $true
            $psi.RedirectStandardError = $true
            $psi.UseShellExecute = $false
            $psi.CreateNoWindow = $true
            $p = [System.Diagnostics.Process]::Start($psi)
            $out = $p.StandardOutput.ReadToEnd()
            $err = $p.StandardError.ReadToEnd()
            $p.WaitForExit()
            if ($out) { Write-Output ($out.TrimEnd("`r", "`n")) }
            if ($err) { [Console]::Error.WriteLine($err.TrimEnd("`r", "`n")) }
            $script:TaskExitCode = $p.ExitCode
        }
        default {
            Write-Error "unknown task: $Name"
            $script:TaskExitCode = 2
        }
    }
}

if ($Task -eq "echo-json") { $Task = "json-demo" }
if ($Task -eq "shell") { $Task = "sh" }

if ($Target -eq "Phone") {
    $phoneCmd = Get-PhoneTaskCommand -Name $Task -Extra (Get-CommandText)
    Invoke-PhoneRelay -RelayCommand $phoneCmd
}

if ($Target -eq "HostRun") {
    $hostCmd = Get-HostRunTaskCommand -Name $Task -Extra (Get-CommandText)
    Invoke-LocalHostRun -RunCommand $hostCmd
}

$script:TaskExitCode = 0
Invoke-LocalTask -Name $Task
exit $script:TaskExitCode
