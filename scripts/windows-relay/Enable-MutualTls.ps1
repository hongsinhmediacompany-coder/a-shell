<#
.SYNOPSIS
  Enroll Windows client certs and print the a-Shell mutualTLS enable checklist.

.DESCRIPTION
  Generates a client CA + client cert/key (via New-AShellRelayClientCerts.ps1),
  then prints phone + Windows steps for mutualTLS while keeping the relay token.

  Never commits certs. Output goes to -OutputDir (gitignored patterns apply).

.PARAMETER OutputDir
  Directory for generated certs (default: C:\ashell-relay or .\certs under this folder).

.PARAMETER HostAddress
  Optional iPhone LAN IP. When set with -SmokeTest, runs a mutualTLS Invoke.

.PARAMETER Port
  Relay port for smoke test (default 8765).

.PARAMETER Token
  Relay token (X-Token). Falls back to $env:RELAY_TOKEN. Still required with mTLS.

.PARAMETER CertPath
  Path to phone .relay-cert.pem on Windows (server trust).

.PARAMETER SmokeTest
  After enroll hints, call Invoke-AShellRelay with -ClientCert/-ClientKey.

.PARAMETER SkipGenerate
  Do not regenerate certs; reuse existing client.pem / client.key in OutputDir.

.EXAMPLE
  .\Enable-MutualTls.ps1 -OutputDir C:\ashell-relay

.EXAMPLE
  $env:RELAY_TOKEN = "<token>"
  .\Enable-MutualTls.ps1 -OutputDir C:\ashell-relay -HostAddress 192.168.1.20 -SmokeTest
#>
[CmdletBinding()]
param(
    [string]$OutputDir = "",

    [string]$HostAddress = "",

    [ValidateRange(1, 65535)]
    [int]$Port = 8765,

    [string]$Token = "",

    [string]$CertPath = "",

    [switch]$SmokeTest,

    [switch]$SkipGenerate
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$here = $PSScriptRoot
$gen = Join-Path $here "New-AShellRelayClientCerts.ps1"
$invoke = Join-Path $here "Invoke-AShellRelay.ps1"

if (-not (Test-Path -LiteralPath $gen)) {
    throw "New-AShellRelayClientCerts.ps1 not found at $gen"
}

if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    if (Test-Path -LiteralPath "C:\ashell-relay") {
        $OutputDir = "C:\ashell-relay"
    } else {
        $OutputDir = Join-Path $here "certs"
    }
}

New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

$clientPem = Join-Path $OutputDir "client.pem"
$clientKey = Join-Path $OutputDir "client.key"
$clientCaDer = Join-Path $OutputDir ".relay-client-ca.der"

if (-not $SkipGenerate) {
    & $gen -OutputDir $OutputDir
} else {
    foreach ($p in @($clientPem, $clientKey, $clientCaDer)) {
        if (-not (Test-Path -LiteralPath $p)) {
            throw "SkipGenerate set but missing $p — rerun without -SkipGenerate."
        }
    }
    Write-Host "Reusing existing certs in $OutputDir"
}

Write-Host ""
Write-Host "=== a-Shell phone mutualTLS checklist ==="
Write-Host "1) Copy to a-Shell Documents (USB / File Sharing):"
Write-Host "     $clientCaDer"
Write-Host "   Files may hide leading-dot names — rename if needed, restore on device as .relay-client-ca.der"
Write-Host "2) On phone (cwd = Documents):"
Write-Host "     sh Enable-AShellRelayLan.sh --mutual-tls"
Write-Host "     relay on"
Write-Host "     relay status    # confirm mutualTLS=true; note Wi-Fi IP + token"
Write-Host "3) Keep RELAY_TOKEN (mTLS does not replace the token)."
Write-Host "4) Copy phone .relay-cert.pem to Windows if you do not already have it."
Write-Host "5) Invoke with client cert + key:"
Write-Host ('     $env:RELAY_TOKEN = "<token>"')
Write-Host ("     .\Invoke-AShellRelay.ps1 -HostAddress <PHONE_IP> -Command `"pwd`" ``")
Write-Host ("       -ClientCert `"$clientPem`" -ClientKey `"$clientKey`"")
Write-Host ""
Write-Host "Private files (do NOT commit / do NOT copy CA key to phone):"
Write-Host "  client-ca.key, client-ca.pem, client.key, client.pem"
Write-Host ""

if (-not $SmokeTest) {
    return
}

if ([string]::IsNullOrWhiteSpace($HostAddress)) {
    throw "SmokeTest requires -HostAddress (iPhone LAN IP)."
}
if ([string]::IsNullOrWhiteSpace($Token)) {
    $Token = $env:RELAY_TOKEN
}
if ([string]::IsNullOrWhiteSpace($Token)) {
    throw "SmokeTest requires -Token or RELAY_TOKEN (mTLS keeps the token)."
}
if ([string]::IsNullOrWhiteSpace($CertPath)) {
    $candidates = @(
        (Join-Path $OutputDir ".relay-cert.pem"),
        (Join-Path $here ".relay-cert.pem"),
        ".\.relay-cert.pem"
    )
    $CertPath = $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
}
if ([string]::IsNullOrWhiteSpace($CertPath) -or -not (Test-Path -LiteralPath $CertPath)) {
    throw "SmokeTest needs phone .relay-cert.pem (-CertPath or place it in $OutputDir)."
}
if (-not (Test-Path -LiteralPath $invoke)) {
    throw "Invoke-AShellRelay.ps1 not found at $invoke"
}

Write-Host "SmokeTest: Invoke-AShellRelay -ClientCert/-ClientKey against $HostAddress:$Port"
& $invoke -HostAddress $HostAddress -Port $Port -CertPath $CertPath -Token $Token `
    -Command "echo mtls-ok" -ClientCert $clientPem -ClientKey $clientKey
exit $LASTEXITCODE
