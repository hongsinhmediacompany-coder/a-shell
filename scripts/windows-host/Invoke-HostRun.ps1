<#
.SYNOPSIS
  Thin client for the local windows-host POST /run listener.

.DESCRIPTION
  Posts a command line to http://127.0.0.1:<port>/run with X-Token and
  optional X-Cwd, matching a-Shell relay JSON {stdout,stderr,status}.
  Uses curl.exe by default (same spirit as Invoke-AShellRelay.ps1).
  Pass -UseInvokeWebRequest if curl.exe is unavailable.

  Optional HTTPS / mutualTLS: -UseHttps with -ClientCert/-ClientKey when a
  TLS terminator (or future HTTPS listener) sits in front of HostRelay.
  Token is still required — mTLS does not replace HOST_RELAY_TOKEN.

.PARAMETER Command
  Command line to execute on the host via the local listener.

.PARAMETER HostAddress
  Listener address (default 127.0.0.1).

.PARAMETER Port
  Listener port (default 8767).

.PARAMETER Token
  X-Token; falls back to $env:HOST_RELAY_TOKEN then $env:RELAY_TOKEN.

.PARAMETER Cwd
  Optional X-Cwd (absolute, or relative to the listener WorkspaceRoot).

.PARAMETER Raw
  Print raw JSON instead of formatting stdout/stderr/status.

.PARAMETER UseInvokeWebRequest
  Use Invoke-WebRequest instead of curl.exe. Incompatible with client certs.

.PARAMETER UseHttps
  Use https:// instead of http:// (TLS terminator / optional HostRelay HTTPS).

.PARAMETER CertPath
  Optional CA / server PEM for curl --cacert when -UseHttps.

.PARAMETER ClientCert
  Optional client certificate PEM (mutualTLS via curl --cert).

.PARAMETER ClientKey
  Optional client private key PEM (mutualTLS via curl --key).

.EXAMPLE
  $env:HOST_RELAY_TOKEN = "..."
  .\Invoke-HostRun.ps1 -Command "echo hello"

.EXAMPLE
  .\Invoke-HostRun.ps1 -Command "echo hello" -Raw

.EXAMPLE
  .\Invoke-HostRun.ps1 -Command "echo hello" -UseHttps `
    -ClientCert .\certs\client.pem -ClientKey .\certs\client.key
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Command,

    [string]$HostAddress = "127.0.0.1",

    [ValidateRange(1, 65535)]
    [int]$Port = 8767,

    [string]$Token = "",

    [string]$Cwd,

    [switch]$Raw,

    [switch]$UseInvokeWebRequest,

    [switch]$UseHttps,

    [string]$CertPath = "",

    [string]$ClientCert,

    [string]$ClientKey
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($Token)) {
    if (-not [string]::IsNullOrWhiteSpace($env:HOST_RELAY_TOKEN)) {
        $Token = $env:HOST_RELAY_TOKEN
    } elseif (-not [string]::IsNullOrWhiteSpace($env:RELAY_TOKEN)) {
        $Token = $env:RELAY_TOKEN
    }
}
if ([string]::IsNullOrWhiteSpace($Token)) {
    throw "Token missing. Pass -Token or set HOST_RELAY_TOKEN / RELAY_TOKEN (printed by Start-HostRelay.ps1)."
}

if ($ClientCert -or $ClientKey) {
    if (-not $ClientCert -or -not $ClientKey) {
        throw "When using mutual TLS, pass both -ClientCert and -ClientKey."
    }
    if (-not (Test-Path -LiteralPath $ClientCert)) { throw "Client cert not found: $ClientCert" }
    if (-not (Test-Path -LiteralPath $ClientKey)) { throw "Client key not found: $ClientKey" }
    if (-not $UseHttps) {
        Write-Warning "Client certs set without -UseHttps; enabling HTTPS scheme."
        $UseHttps = $true
    }
}

$scheme = if ($UseHttps) { "https" } else { "http" }
$url = "{0}://{1}:{2}/run" -f $scheme, $HostAddress, $Port

function Show-RelayResult {
    param([string]$Body)
    if ($Raw) {
        Write-Output $Body
        return
    }
    try {
        $json = $Body | ConvertFrom-Json
    } catch {
        Write-Output $Body
        throw "Response was not JSON. Raw body printed above."
    }
    if ($null -ne $json.stdout -and $json.stdout.Length -gt 0) {
        Write-Output $json.stdout.TrimEnd("`r", "`n")
    }
    if ($null -ne $json.stderr -and $json.stderr.Length -gt 0) {
        [Console]::Error.WriteLine($json.stderr.TrimEnd("`r", "`n"))
    }
    $status = 0
    if ($null -ne $json.status) { $status = [int]$json.status }
    if ($status -ne 0) {
        exit $status
    }
}

if ($ClientCert -and $UseInvokeWebRequest) {
    throw "Client certificates require curl.exe (omit -UseInvokeWebRequest)."
}

if (-not $UseInvokeWebRequest) {
    $curlCmd = Get-Command curl.exe -ErrorAction SilentlyContinue
    if (-not $curlCmd) {
        if ($ClientCert -or $UseHttps) {
            throw "curl.exe required for HTTPS / mutualTLS HostRun. Install curl or use Windows 10/11 built-in curl.exe."
        }
        Write-Warning "curl.exe not found; falling back to Invoke-WebRequest."
        $UseInvokeWebRequest = $true
    }
}

if ($UseInvokeWebRequest) {
    $headers = @{ "X-Token" = $Token }
    if ($Cwd) { $headers["X-Cwd"] = $Cwd }
    try {
        $resp = Invoke-WebRequest -Uri $url -Method POST -Headers $headers -Body $Command -ContentType "text/plain; charset=utf-8" -UseBasicParsing
    } catch {
        $ex = $_.Exception
        if ($ex.Response) {
            $code = [int]$ex.Response.StatusCode
            $reader = New-Object System.IO.StreamReader($ex.Response.GetResponseStream())
            $errBody = $reader.ReadToEnd()
            $reader.Close()
            Write-Error ("HTTP {0}: {1}" -f $code, $errBody.Trim())
        }
        throw
    }
    Show-RelayResult -Body $resp.Content
    return
}

$curl = (Get-Command curl.exe).Source
$args = @(
    "-sS",
    "-X", "POST",
    "-H", "X-Token: $Token",
    "--data-binary", $Command,
    "--fail-with-body",
    $url
)
if ($Cwd) {
    $args = @("-H", "X-Cwd: $Cwd") + $args
}
if ($CertPath) {
    if (-not (Test-Path -LiteralPath $CertPath)) { throw "CertPath not found: $CertPath" }
    $args = @("--cacert", $CertPath) + $args
}
if ($ClientCert) {
    $args = @("--cert", $ClientCert, "--key", $ClientKey) + $args
}

Write-Verbose ("Running: {0} {1}" -f $curl, ($args -join " "))
$stdout = & $curl @args
$exit = $LASTEXITCODE
if ($exit -ne 0) {
    if ($stdout) { Write-Error $stdout }
    throw "curl.exe failed with exit code $exit (is Start-HostRelay.ps1 listening on ${url}?)."
}
Show-RelayResult -Body $stdout
