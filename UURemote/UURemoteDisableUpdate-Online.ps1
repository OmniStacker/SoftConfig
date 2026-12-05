# UU Remote - launch the update-disabler (MAS-style one-liner)
#
#   irm https://raw.githubusercontent.com/OmniStacker/SoftConfig/main/UURemote/UURemoteDisableUpdate-Online.ps1 | iex
#
# This file is intentionally PURE ASCII and has NO BOM, so it works both as
# "irm ... | iex" and as a saved .ps1 file (Windows PowerShell 5.1 reads
# BOM-less files as ANSI; non-ASCII characters would be mangled and break parsing).
# All Chinese UI text lives in UURemoteDisableUpdate-Local.ps1, which is UTF-8 with BOM.
#
# No param() block and no #Requires: both break when the text is piped to iex
# after a leading BOM, and they are not needed here.

$ErrorActionPreference = 'Stop'

$Base = 'https://raw.githubusercontent.com/OmniStacker/SoftConfig/main/UURemote'
$Main = 'UURemoteDisableUpdate-Local.ps1'

function Show-Line {
    param([string]$Text, [string]$Color = 'Gray')
    Write-Host $Text -ForegroundColor $Color
}

Show-Line ""
Show-Line "  ==============================================================" 'DarkCyan'
Show-Line "   UU Remote - disable forced update   (remote launcher)" 'Cyan'
Show-Line "  ==============================================================" 'DarkCyan'
Show-Line ""

if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT) {
    Show-Line "  [X] Windows only." 'Red'
    return
}

$isAdmin = $false
try {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $pr = New-Object Security.Principal.WindowsPrincipal($id)
    $isAdmin = $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch {
    $isAdmin = $false
}

# ---------- not elevated: fetch, then relaunch elevated ----------
if (-not $isAdmin) {
    Show-Line "  [!] Administrator rights are required to write into Program Files." 'Yellow'
    Show-Line "      Requesting elevation (a UAC prompt will appear) ..." 'Yellow'
    Show-Line ""

    $tmp = Join-Path $env:TEMP $Main
    try {
        Invoke-WebRequest -Uri ($Base + '/' + $Main) -OutFile $tmp -UseBasicParsing -ErrorAction Stop
    } catch {
        Show-Line ("  [X] Download failed: " + $_.Exception.Message) 'Red'
        Show-Line "      - check network / proxy and retry" 'Yellow'
        Show-Line ("      - or download manually: " + $Base + '/' + $Main) 'Yellow'
        return
    }

    try {
        Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $tmp + '"')
        )
        Show-Line "  [OK] Started in a new elevated window. Continue there." 'Green'
        Show-Line "       This window can be closed." 'DarkGray'
    } catch {
        Show-Line ("  [X] Elevation failed: " + $_.Exception.Message) 'Red'
        Show-Line "      (did you click No on the UAC prompt?)" 'DarkGray'
        Show-Line "      Manual steps:" 'Yellow'
        Show-Line "      1) Start menu -> Windows PowerShell -> Run as administrator" 'Yellow'
        Show-Line "      2) Run the same one-liner again" 'Yellow'
        Show-Line ("      3) main script already saved at: " + $tmp) 'Gray'
    }
    return
}

# ---------- elevated: fetch main script and show its menu ----------
try {
    Show-Line "  Fetching main program ..." 'DarkGray'
    $code = Invoke-RestMethod -Uri ($Base + '/' + $Main) -UseBasicParsing -ErrorAction Stop
    if (-not $code) { throw 'empty response' }

    # Strip BOM: otherwise iex sees "#Requires"/"param()" as command names.
    $code = ([string]$code).TrimStart([char]0xFEFF)

    Show-Line "  [OK] Handing over to the menu." 'Green'
    $sb = [ScriptBlock]::Create($code)
    & $sb
} catch {
    Show-Line ""
    Show-Line ("  [X] Failed to start: " + $_.Exception.Message) 'Red'
    Show-Line "      - cannot reach GitHub: check network / proxy and retry" 'Yellow'
    Show-Line ("      - manual download: " + $Base + '/' + $Main) 'Yellow'
    Show-Line "      - then right-click it -> Run with PowerShell (as administrator)" 'Gray'
}
