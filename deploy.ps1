<#
.SYNOPSIS
    Deploys Rogue Mini Suite (ForeverRogueAlerts) runtime files to your local WoW Forever
    Interface\AddOns folder and optionally builds a clean CurseForge-ready ZIP archive.

.EXAMPLE
    .\deploy.ps1
    Deploys using the saved path in .deploy.local.json, $env:WOW_FOREVER_ADDONS, or auto-detection.

.EXAMPLE
    .\deploy.ps1 -AddOnsDir "D:\World of Warcraft\_forever_\Interface\AddOns"
    Saves the AddOns folder path to .deploy.local.json and deploys immediately.

.EXAMPLE
    .\deploy.ps1 -Package
    Deploys locally (if AddOnsDir is found) and builds dist\ForeverRogueAlerts.zip for upload/inspection.
#>
[CmdletBinding()]
param(
    [string]$AddOnsDir,
    [string]$Version,
    [switch]$Package,
    [switch]$SkipDeploy
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$AddonName = 'ForeverRogueAlerts'
$RepoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$LocalConfigPath = Join-Path $RepoRoot '.deploy.local.json'

# Runtime files and folders to copy into Interface\AddOns\ForeverRogueAlerts
$RuntimeItems = @(
    'ForeverRogueAlerts.toc',
    'RMSPixelRender.lua',
    'ForeverRogueAlerts.lua',
    'RMSCombatTimers.lua',
    'RMSEnergy.lua',
    'RMSAbilityTimers.lua',
    'RMSRevamp.lua',
    'Arc',
    'Art',
    'Combo',
    'README.txt'
)

function Resolve-Version {
    param([string]$ExplicitVersion)

    if ($ExplicitVersion) {
        return $ExplicitVersion
    }

    $changelogPath = Join-Path $RepoRoot 'CHANGELOG.md'
    if (Test-Path -LiteralPath $changelogPath) {
        foreach ($line in Get-Content -LiteralPath $changelogPath) {
            if ($line -match '^##\s+([0-9]+\.[0-9]+\.[0-9]+[^\s]*)') {
                return $Matches[1]
            }
        }
    }

    return '1.5.4'
}

function Resolve-AddOnsDir {
    param([string]$ExplicitDir)

    if ($ExplicitDir) {
        return $ExplicitDir
    }

    if (Test-Path -LiteralPath $LocalConfigPath) {
        try {
            $cfg = Get-Content -LiteralPath $LocalConfigPath -Raw | ConvertFrom-Json
            if ($cfg.addOnsDir -and (Test-Path -LiteralPath $cfg.addOnsDir)) {
                return $cfg.addOnsDir
            }
        } catch {
            Write-Warning "Could not read ${LocalConfigPath}: $_"
        }
    }

    if ($env:WOW_FOREVER_ADDONS -and (Test-Path -LiteralPath $env:WOW_FOREVER_ADDONS)) {
        return $env:WOW_FOREVER_ADDONS
    }

    $candidates = @(
        'D:\World of Warcraft\_forever_\Interface\AddOns',
        'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns',
        'C:\Program Files\World of Warcraft\_forever_\Interface\AddOns',
        'E:\World of Warcraft\_forever_\Interface\AddOns',
        'C:\Games\World of Warcraft\_forever_\Interface\AddOns',
        'D:\Games\World of Warcraft\_forever_\Interface\AddOns',
        'E:\Games\World of Warcraft\_forever_\Interface\AddOns'
    )

    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) {
            return $candidate
        }
    }

    return $null
}

function Copy-AddonFiles {
    param(
        [string]$DestinationDir,
        [string]$StampVersion
    )

    if (Test-Path -LiteralPath $DestinationDir) {
        Remove-Item -LiteralPath $DestinationDir -Recurse -Force
    }
    New-Item -ItemType Directory -Path $DestinationDir -Force | Out-Null

    foreach ($item in $RuntimeItems) {
        $src = Join-Path $RepoRoot $item
        if (-not (Test-Path -LiteralPath $src)) {
            throw "Required addon runtime item not found: $src"
        }
        $dst = Join-Path $DestinationDir $item
        Copy-Item -LiteralPath $src -Destination $dst -Recurse -Force
    }

    if ($StampVersion) {
        $tocPath = Join-Path $DestinationDir "$AddonName.toc"
        if (Test-Path -LiteralPath $tocPath) {
            $tocText = Get-Content -LiteralPath $tocPath -Raw
            $tocText = $tocText -replace '@project-version@', $StampVersion
            Set-Content -LiteralPath $tocPath -Value $tocText -Encoding UTF8 -NoNewline
        }
    }
}

$resolvedVersion = Resolve-Version -ExplicitVersion $Version

if (-not $SkipDeploy) {
    $resolvedAddOns = Resolve-AddOnsDir -ExplicitDir $AddOnsDir

    if (-not $resolvedAddOns) {
        Write-Host ""
        Write-Host "Could not auto-detect your WoW Forever Interface\AddOns folder." -ForegroundColor Yellow
        Write-Host "Run once with -AddOnsDir to save it for future runs, for example:" -ForegroundColor Yellow
        Write-Host '  .\deploy.ps1 -AddOnsDir "D:\World of Warcraft\_forever_\Interface\AddOns"' -ForegroundColor Cyan
        Write-Host ""
        if (-not $Package) {
            exit 1
        }
    } else {
        if (-not (Test-Path -LiteralPath $resolvedAddOns)) {
            throw "AddOns directory does not exist: $resolvedAddOns"
        }

        if ($AddOnsDir) {
            @{ addOnsDir = $resolvedAddOns } | ConvertTo-Json | Set-Content -LiteralPath $LocalConfigPath -Encoding UTF8
            Write-Host "Saved WoW Forever AddOns path to .deploy.local.json" -ForegroundColor DarkGray
        }

        $targetDir = Join-Path $resolvedAddOns $AddonName
        Copy-AddonFiles -DestinationDir $targetDir -StampVersion $resolvedVersion

        Write-Host "Deployed $AddonName ($resolvedVersion) -> $targetDir" -ForegroundColor Green
        Write-Host "In WoW Forever, run /reload to load the updated files (or restart if new files were added to the TOC)." -ForegroundColor Gray
    }
}

if ($Package) {
    $distDir = Join-Path $RepoRoot 'dist'
    $stageRoot = Join-Path $distDir '_stage'
    $stageAddon = Join-Path $stageRoot $AddonName
    $zipPath = Join-Path $distDir "$AddonName-$resolvedVersion.zip"

    if (Test-Path -LiteralPath $stageRoot) {
        Remove-Item -LiteralPath $stageRoot -Recurse -Force
    }
    if (Test-Path -LiteralPath $zipPath) {
        Remove-Item -LiteralPath $zipPath -Force
    }

    New-Item -ItemType Directory -Path $distDir -Force | Out-Null
    Copy-AddonFiles -DestinationDir $stageAddon -StampVersion $resolvedVersion

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::CreateFromDirectory(
        $stageRoot,
        $zipPath,
        [System.IO.Compression.CompressionLevel]::Optimal,
        $false
    )
    Remove-Item -LiteralPath $stageRoot -Recurse -Force

    Write-Host "Built CurseForge-ready archive -> $zipPath" -ForegroundColor Green
}
