<#
.SYNOPSIS
  Register Start Menu shortcuts that wrap Invoke-RunTask (Shortcuts-like launchers).

.DESCRIPTION
  Creates .lnk shortcuts under the current user's Start Menu Programs folder
  (default: a-Shell Host). Each shortcut runs Launch-RunTask.cmd with a preset
  -Target Local|Phone|HostRun and task name — similar to iOS Shortcuts
  "Execute Command" pinned actions.

  Does not write secrets into shortcuts. Phone / HostRun presets expect
  ASHELL_HOST / RELAY_TOKEN / HOST_RELAY_TOKEN (or secrets.env via profile).

.PARAMETER Name
  Shortcut display name (without .lnk). Required unless -PresetFile or -AllDefaults.

.PARAMETER Target
  Local (default), Phone, HostRun, or Host.

.PARAMETER Task
  demo | json-demo | secrets-smoke | health | sh

.PARAMETER Command
  Extra argv for task sh (e.g. 'echo hello').

.PARAMETER FolderName
  Start Menu Programs subfolder (default: a-Shell Host).

.PARAMETER PresetFile
  Optional JSON array of presets. See launcher.presets.example.json.

.PARAMETER AllDefaults
  Install the built-in Local demo/json-demo/health/secrets-smoke shortcuts.

.PARAMETER Unregister
  Remove matching shortcut(s) instead of creating them.

.PARAMETER WhatIf
  Show what would be created/removed without writing.

.EXAMPLE
  .\Register-StartMenuShortcut.ps1 -AllDefaults

.EXAMPLE
  .\Register-StartMenuShortcut.ps1 -Name "Host demo" -Target Local -Task demo

.EXAMPLE
  .\Register-StartMenuShortcut.ps1 -PresetFile .\launcher.presets.example.json

.EXAMPLE
  .\Register-StartMenuShortcut.ps1 -AllDefaults -Unregister
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$Name = "",

    [ValidateSet("Local", "Phone", "HostRun", "Host")]
    [string]$Target = "Local",

    [ValidateSet("demo", "json-demo", "secrets-smoke", "health", "sh")]
    [string]$Task = "demo",

    [string]$Command = "",

    [string]$FolderName = "a-Shell Host",

    [string]$PresetFile = "",

    [switch]$AllDefaults,

    [switch]$Unregister
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$root = $PSScriptRoot
$launcherCmd = Join-Path $root "Launch-RunTask.cmd"
if (-not (Test-Path -LiteralPath $launcherCmd)) {
    throw "Launch-RunTask.cmd not found at $launcherCmd"
}

$programs = [Environment]::GetFolderPath("Programs")
if ([string]::IsNullOrWhiteSpace($programs)) {
    throw "Could not resolve Start Menu Programs folder."
}
$destDir = Join-Path $programs $FolderName

function Get-DefaultPresets {
    @(
        @{ Name = "a-Shell Local demo"; Target = "Local"; Task = "demo"; Command = "" }
        @{ Name = "a-Shell Local json-demo"; Target = "Local"; Task = "json-demo"; Command = "" }
        @{ Name = "a-Shell Local health"; Target = "Local"; Task = "health"; Command = "" }
        @{ Name = "a-Shell Local secrets-smoke"; Target = "Local"; Task = "secrets-smoke"; Command = "" }
        @{ Name = "a-Shell HostRun demo"; Target = "HostRun"; Task = "demo"; Command = "" }
        @{ Name = "a-Shell Phone demo"; Target = "Phone"; Task = "demo"; Command = "" }
    )
}

function Read-PresetFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Preset file not found: $Path"
    }
    $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    $parsed = $raw | ConvertFrom-Json
    $list = @()
    foreach ($item in @($parsed)) {
        $list += @{
            Name    = [string]$item.Name
            Target  = if ($item.Target) { [string]$item.Target } else { "Local" }
            Task    = if ($item.Task) { [string]$item.Task } else { "demo" }
            Command = if ($item.Command) { [string]$item.Command } else { "" }
        }
    }
    return $list
}

function Build-Arguments {
    param(
        [string]$Tgt,
        [string]$Tsk,
        [string]$Cmd
    )
    $parts = @($Tgt, $Tsk)
    if (-not [string]::IsNullOrWhiteSpace($Cmd)) {
        # Quote the remaining command for cmd.exe → Launch-RunTask.cmd
        $escaped = $Cmd.Replace('"', '\"')
        $parts += "`"$escaped`""
    }
    return ($parts -join " ")
}

function New-Shortcut {
    param(
        [string]$ShortcutName,
        [string]$Tgt,
        [string]$Tsk,
        [string]$Cmd
    )

    if ([string]::IsNullOrWhiteSpace($ShortcutName)) {
        throw "Shortcut Name is required."
    }
    if ($Tgt -eq "Host") { $Tgt = "HostRun" }

    $safeName = ($ShortcutName -replace '[<>:"/\\|?*]', '_').Trim()
    $lnkPath = Join-Path $destDir ($safeName + ".lnk")
    $args = Build-Arguments -Tgt $Tgt -Tsk $Tsk -Cmd $Cmd

    if ($Unregister) {
        if (Test-Path -LiteralPath $lnkPath) {
            if ($PSCmdlet.ShouldProcess($lnkPath, "Remove shortcut")) {
                Remove-Item -LiteralPath $lnkPath -Force
                Write-Host "Removed $lnkPath"
            }
        } else {
            Write-Host "Skip (missing): $lnkPath"
        }
        return
    }

    if (-not (Test-Path -LiteralPath $destDir)) {
        if ($PSCmdlet.ShouldProcess($destDir, "Create Start Menu folder")) {
            New-Item -ItemType Directory -Force -Path $destDir | Out-Null
        }
    }

    if ($PSCmdlet.ShouldProcess($lnkPath, "Create shortcut → Launch-RunTask.cmd $args")) {
        $wsh = New-Object -ComObject WScript.Shell
        $sc = $wsh.CreateShortcut($lnkPath)
        $sc.TargetPath = $launcherCmd
        $sc.Arguments = $args
        $sc.WorkingDirectory = $root
        $sc.WindowStyle = 1
        $sc.Description = "a-Shell windows-host: $Tgt $Tsk"
        $sc.Save()
        Write-Host "Created $lnkPath"
        Write-Host "  -> $launcherCmd $args"
        if ($Tgt -eq "Phone") {
            Write-Host "  Phone note: set ASHELL_HOST (+ RELAY_TOKEN / ASHELL_TOKEN) before launching."
        }
        if ($Tgt -eq "HostRun") {
            Write-Host "  HostRun note: start Start-HostRelay.ps1 first; set HOST_RELAY_TOKEN."
        }
    }
}

$presets = @()
if ($AllDefaults) {
    $presets += Get-DefaultPresets
}
if (-not [string]::IsNullOrWhiteSpace($PresetFile)) {
    $presets += Read-PresetFile -Path $PresetFile
}
if (-not [string]::IsNullOrWhiteSpace($Name)) {
    $presets += @{ Name = $Name; Target = $Target; Task = $Task; Command = $Command }
}

if ($presets.Count -eq 0) {
    throw "Pass -Name, -AllDefaults, and/or -PresetFile. See launcher.presets.example.json."
}

foreach ($p in $presets) {
    New-Shortcut -ShortcutName $p.Name -Tgt $p.Target -Tsk $p.Task -Cmd $p.Command
}

if ($Unregister -and (Test-Path -LiteralPath $destDir)) {
    $left = @(Get-ChildItem -LiteralPath $destDir -Filter *.lnk -ErrorAction SilentlyContinue)
    if ($left.Count -eq 0) {
        if ($PSCmdlet.ShouldProcess($destDir, "Remove empty Start Menu folder")) {
            Remove-Item -LiteralPath $destDir -Force -ErrorAction SilentlyContinue
            Write-Host "Removed empty folder $destDir"
        }
    }
}
