<#
Vivaldi Dual Panels

The setup functions below read, back up, and replace Vivaldi's local UI bundle.
Each patch rule names an exact text match and its replacement. Both are plain
text in the Patch rules section. The installer uses no network requests.
#>
[CmdletBinding()]
param(
    [ValidateSet('Install', 'Restore')][string]$Action,
    [string]$ApplicationDirectory
)

$ErrorActionPreference = 'Stop'
$interactive = !$Action
$encoding = [Text.UTF8Encoding]::new($false, $true)
$testedOriginalHash = '__TESTED_ORIGINAL_HASH__'
$legacyInstall = '128F0BB5D8ABE370AAB7822F672B5246DDE79E970B69213FC9F3504874CC6A60'
$panelsMarker = 'xeida.native-split-panels.v3'
$extensionsMarker = '/* XEIDA_DUAL_PANELS_EXTENSION_ORDER_V1 */'
$widthMarker = '/* XEIDA_DUAL_PANELS_WIDTH_V1 */'
$autoHideMarker = '/* XEIDA_DUAL_PANELS_AUTO_HIDE_V1 */'
$comparison = [StringComparison]::Ordinal

function Get-TextHash([string]$Value) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash($encoding.GetBytes($Value))).Replace('-', '') }
    finally { $sha.Dispose() }
}

function Get-PatchedText([string]$Source, [array]$Rules, [switch]$Reverse) {
    $skipped = @()
    $ordered = @($Rules.Clone())
    if ($Reverse) { [Array]::Reverse($ordered) }
    foreach ($rule in $ordered) {
        if ($Reverse) { $find = $rule.after; $insert = $rule.before }
        else { $find = $rule.before; $insert = $rule.after }
        $begin = 0
        $end = $Source.Length
        if ($rule.start) {
            $begin = $Source.IndexOf($rule.start, $comparison)
            if ($begin -ge 0) { $end = $Source.IndexOf($rule.end, $begin, $comparison) }
        }
        $index = -1
        if ($begin -ge 0 -and $end -gt $begin) {
            $index = $Source.IndexOf($find, $begin, $end - $begin, $comparison)
        }
        $duplicate = $false
        if ($index -ge 0) {
            $next = $index + $find.Length
            $duplicate = $Source.IndexOf($find, $next, $end - $next, $comparison) -ge 0
        }
        if ($index -lt 0 -or $duplicate) {
            if (!$rule.optional) { throw "This Vivaldi build changed $($rule.name). No files were changed." }
            $skipped += $rule.name
            continue
        }
        $Source = $Source.Remove($index, $find.Length).Insert($index, $insert)
    }
    return @{ Text = $Source; Skipped = $skipped }
}

function Invoke-VivaldiSetup([string]$app, [string]$choice) {
    $exe = Get-Item -LiteralPath (Join-Path $app 'vivaldi.exe')
    $version = $exe.VersionInfo.ProductVersion
    if ($version -notmatch '^\d+\.\d+\.\d+\.\d+$') { throw 'Could not identify the Vivaldi version.' }
    $bundle = Join-Path $app "$version\resources\vivaldi\bundle.js"
    if (!(Test-Path -LiteralPath $bundle -PathType Leaf)) { throw "The UI file for Vivaldi $version was not found." }
    $backup = "$bundle.xeida-original.bak"

    $prefix = $app.TrimEnd('\') + '\'
    $running = Get-Process -Name vivaldi -ErrorAction SilentlyContinue | Where-Object {
        $_.Path -and $_.Path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)
    } | Select-Object -First 1
    if ($running) { throw 'Fully quit Vivaldi, then retry.' }

    $live = [IO.File]::ReadAllText($bundle, $encoding)
    $liveHash = (Get-FileHash -LiteralPath $bundle).Hash
    $hasBackup = Test-Path -LiteralPath $backup -PathType Leaf
    $original = $live
    $originalHash = $liveHash
    if ($hasBackup) {
        $original = [IO.File]::ReadAllText($backup, $encoding)
        $originalHash = (Get-FileHash -LiteralPath $backup).Hash
        if ($original.Contains('xeida.native-split-panels.v3')) { throw 'The saved original already contains the mod.' }
    } elseif ($live.Contains('xeida.native-split-panels.v3')) {
        throw 'The installed mod has no original backup for this Vivaldi version.'
    }
    if ((Get-TextHash $original) -ne $originalHash) { throw 'Unrecognized encoding in the original UI file.' }

    $hasPanels = $live.Contains($panelsMarker)
    $hasExtensionEditor = $live.Contains($extensionsMarker)
    $hasWidthUpdate = $live.Contains($widthMarker)
    $hasAutoHide = $live.Contains($autoHideMarker)
    if ($choice -eq 'Restore') {
        if (!$hasPanels) { Write-Host 'Dual Panels is already removed.'; return }
        $rules = if ($hasExtensionEditor) { $patchRules + $extensionRules } else { $patchRules }
        if ($hasWidthUpdate) { $rules += $widthRules }
        if ($hasAutoHide) { $rules += $autoHideRules }
        $result = Get-PatchedText $live $rules -Reverse
    } else {
        if ($hasAutoHide) {
            Write-Host 'This version of Dual Panels is already installed.'
            return
        }
        if ($originalHash -ne $testedOriginalHash) {
            Write-Host 'Checking the patch against this Vivaldi build...'
        }
        $source = if ($liveHash -eq $legacyInstall) { $original } else { $live }
        $rules = @()
        if (!$hasPanels) { $rules += $patchRules }
        if (!$hasExtensionEditor) { $rules += $extensionRules }
        if (!$hasWidthUpdate) { $rules += $widthRules }
        $rules += $autoHideRules
        $result = Get-PatchedText $source $rules
    }
    $replacement = $result.Text
    $skipped = $result.Skipped

    $pending = "$bundle.xeida-$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllText($pending, $replacement, $encoding)
        if ((Get-FileHash -LiteralPath $bundle).Hash -ne $liveHash) { throw 'Vivaldi changed during setup. Try again.' }
        if ($hasBackup) { [IO.File]::Replace($pending, $bundle, [NullString]::Value) }
        else { [IO.File]::Replace($pending, $bundle, $backup) }
        if ((Get-FileHash -LiteralPath $bundle).Hash -ne (Get-TextHash $replacement)) { throw 'Could not verify the installed file.' }
    } finally {
        if (Test-Path -LiteralPath $pending) { Remove-Item -LiteralPath $pending }
    }

    if ($choice -eq 'Restore') { Write-Host 'Dual Panels removed.' }
    else {
        Write-Host 'Dual Panels installed. Reopen Vivaldi and enable Both in Settings > Panel > Panel Position.'
        foreach ($feature in $skipped) { Write-Host "Skipped $feature" }
    }
}

# Patch rules
# The original and replacement JavaScript are shown in PowerShell here-strings.
$patchRules = @(
__PATCH_RULES__
)
$extensionRules = @(
__EXTENSION_RULES__
)
$widthRules = @(
__WIDTH_RULES__
)
$autoHideRules = @(
__AUTO_HIDE_RULES__
)

# Installer menu
try {
    if (!$ApplicationDirectory) {
        $candidates = @(
            (Join-Path $env:LOCALAPPDATA 'Vivaldi\Application'),
            (Join-Path $env:ProgramFiles 'Vivaldi\Application')
        )
        if (${env:ProgramFiles(x86)}) { $candidates += Join-Path ${env:ProgramFiles(x86)} 'Vivaldi\Application' }
        $roots = @($candidates | Where-Object { Test-Path -LiteralPath (Join-Path $_ 'vivaldi.exe') } | Select-Object -Unique)
        if ($roots.Count -eq 1) { $ApplicationDirectory = $roots[0] }
        elseif ($interactive) {
            $roots | ForEach-Object { Write-Host $_ }
            $ApplicationDirectory = (Read-Host 'Enter the folder containing vivaldi.exe').Trim('"')
            if (!$ApplicationDirectory) { return }
        } else { throw 'Specify -ApplicationDirectory to choose your Vivaldi installation.' }
    }
    $app = (Resolve-Path -LiteralPath $ApplicationDirectory).Path
    if (!$interactive) {
        Invoke-VivaldiSetup $app $Action
        return
    }
    Write-Host 'Vivaldi Dual Panels v1.1.2'
    Write-Host $app
    while ($true) {
        Write-Host '[I] Install or reapply, [R] restore original, [Enter] close'
        $answer = (Read-Host).Trim()
        if (!$answer) { return }
        if ($answer -notin @('I', 'R')) {
            Write-Host 'Choose I, R, or Enter.' -ForegroundColor Yellow
            continue
        }
        $choice = if ($answer -eq 'I') { 'Install' } else { 'Restore' }
        try { Invoke-VivaldiSetup $app $choice }
        catch { Write-Host $_.Exception.Message -ForegroundColor Red }
    }
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
}
