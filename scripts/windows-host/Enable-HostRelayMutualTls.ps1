<#
.SYNOPSIS
  Optional mutualTLS materials + checklist for windows-host HostRelay (LAN hardening).

.DESCRIPTION
  HostRelay defaults to HTTP loopback + token (no TLS). This helper is optional:

  - Generates client CA/cert/key into a local output dir (gitignored patterns).
  - Documents when to use them: prefer loopback; if you front HostRelay with HTTPS
    (reverse proxy) or a future https:// listener, pass -ClientCert/-ClientKey to
    Invoke-HostRun / Invoke-RunTask -Target HostRun.
  - Token remains required (HOST_RELAY_TOKEN / RELAY_TOKEN) — mTLS does not replace it.

  For phone a-Shell mutualTLS, use ../windows-relay/Enable-MutualTls.ps1 instead.

.PARAMETER OutputDir
  Directory for generated certs (default: .\certs under this folder).

.PARAMETER SkipGenerate
  Reuse existing client.pem / client.key in OutputDir.

.EXAMPLE
  .\Enable-HostRelayMutualTls.ps1
#>
[CmdletBinding()]
param(
    [string]$OutputDir = "",

    [switch]$SkipGenerate
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$here = $PSScriptRoot
$relayGen = Join-Path (Split-Path $here -Parent) "windows-relay\New-AShellRelayClientCerts.ps1"
if (-not (Test-Path -LiteralPath $relayGen)) {
    throw "New-AShellRelayClientCerts.ps1 not found at $relayGen"
}

if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path $here "certs"
}
New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

$clientPem = Join-Path $OutputDir "client.pem"
$clientKey = Join-Path $OutputDir "client.key"

if (-not $SkipGenerate) {
    & $relayGen -OutputDir $OutputDir
} else {
    foreach ($p in @($clientPem, $clientKey)) {
        if (-not (Test-Path -LiteralPath $p)) {
            throw "SkipGenerate set but missing $p"
        }
    }
}

Write-Host ""
Write-Host "=== Optional HostRelay mutualTLS / TLS checklist ==="
Write-Host "Default HostRelay stays: HTTP 127.0.0.1 + HOST_RELAY_TOKEN (no client cert)."
Write-Host "Use this only if you expose HostRelay beyond loopback or terminate TLS in front."
Write-Host ""
Write-Host "1) Prefer: keep Start-HostRelay.ps1 on loopback (no -AllowLan)."
Write-Host "2) If LAN is required: -AllowLan is RCE-with-token — add TLS at a reverse proxy"
Write-Host "   (Caddy/nginx) that requires client certs; keep the HostRelay token."
Write-Host "3) Client materials (gitignored; never commit):"
Write-Host "     $clientPem"
Write-Host "     $clientKey"
Write-Host "     $(Join-Path $OutputDir '.relay-client-ca.der')  # trust store for the proxy / phone"
Write-Host "4) Call the client with certs when the URL is HTTPS:"
Write-Host ('     $env:HOST_RELAY_TOKEN = "<token>"')
Write-Host ("     .\Invoke-HostRun.ps1 -Command `"echo hello`" -UseHttps ``")
Write-Host ("       -ClientCert `"$clientPem`" -ClientKey `"$clientKey`"")
Write-Host "   or: .\Invoke-RunTask.ps1 -Target HostRun demo -UseHttps -ClientCert ... -ClientKey ..."
Write-Host "5) Phone relay mutualTLS (real a-Shell): ../windows-relay/Enable-MutualTls.ps1"
Write-Host ""
Write-Host "Do not commit *.pem / *.key / *.der / *.pfx under scripts/windows-host."
