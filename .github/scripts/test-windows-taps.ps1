param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('x86_64', 'x86')]
    [string]$Architecture
)

$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$batPath = Join-Path $repoRoot 'drv\win32\htap.bat'
$ps1Path = Join-Path $repoRoot 'drv\win32\htap.ps1'

if (-not (Test-Path -LiteralPath $batPath) -or -not (Test-Path -LiteralPath $ps1Path)) {
    throw 'drv\win32 TAP management scripts were not found.'
}

Write-Host ("== Windows {0} TAP script tests ==" -f $Architecture)

function Convert-ToLines {
    param($Output)
    $lines = @()
    foreach ($item in @($Output)) {
        if ($null -ne $item) {
            $lines += [string]$item
        }
    }
    return $lines
}

function Invoke-Htap {
    param(
        [ValidateSet('bat', 'ps1')]
        [string]$Script,
        [string[]]$Arguments
    )

    $argumentList = @($Arguments)
    if ($Script -eq 'bat') {
        $quoted = @()
        foreach ($argument in $argumentList) {
            if ($argument -match '[^\w\.\-]') {
                $quoted += '"' + ($argument -replace '"', '\"') + '"'
            }
            else {
                $quoted += $argument
            }
        }
        $commandLine = '"' + $batPath + '"'
        if ($quoted.Count -gt 0) {
            $commandLine += ' ' + ($quoted -join ' ')
        }
        $rawOutput = & cmd.exe /d /c $commandLine 2>&1
    }
    else {
        $rawOutput = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps1Path @argumentList 2>&1
    }
    $exitCode = $LASTEXITCODE
    $lines = @(Convert-ToLines $rawOutput)

    Write-Host ("[{0}] {1} (exit {2})" -f $Script, ($argumentList -join ' '), $exitCode)
    foreach ($line in $lines) {
        Write-Host ("  {0}" -f $line)
    }
    if ($exitCode -ne 0) {
        throw ("htap.{0} {1} failed with exit code {2}" -f $Script, ($argumentList -join ' '), $exitCode)
    }
    return $lines
}

function Get-TapNames {
    $lines = @(Invoke-Htap -Script 'ps1' -Arguments @('list'))
    $names = @()
    foreach ($line in $lines) {
        if ($line -match '^NAME\s') {
            continue
        }
        $parts = @($line -split "`t", 2)
        if ($parts.Count -lt 2) {
            continue
        }
        $name = $parts[0].Trim()
        if ($name.Length -ge 2 -and $name.StartsWith('"') -and $name.EndsWith('"')) {
            $name = $name.Substring(1, $name.Length - 2)
        }
        if ($name.Length -gt 0) {
            $names += $name
        }
    }
    return $names
}

function Get-NewNames {
    param([string[]]$Before, [string[]]$After)
    $newNames = @()
    foreach ($name in @($After)) {
        if (@($Before) -notcontains $name) {
            $newNames += $name
        }
    }
    return $newNames
}

function Test-SameNameSet {
    param([string[]]$Left, [string[]]$Right)
    $leftSorted = @($Left | Sort-Object -Unique)
    $rightSorted = @($Right | Sort-Object -Unique)
    return (($leftSorted -join "`n") -eq ($rightSorted -join "`n"))
}

function Add-TestTap {
    param([ValidateSet('bat', 'ps1')][string]$Script, [string[]]$Before)
    $output = @(Invoke-Htap -Script $Script -Arguments @('add'))
    $after = @(Get-TapNames)
    $newNames = @(Get-NewNames -Before $Before -After $after)
    if ($newNames.Count -ne 1) {
        throw ("Expected one new TAP after htap.{0} add, got {1}: {2}" -f $Script, $newNames.Count, ($newNames -join ', '))
    }
    $name = $newNames[0]
    $expected = 'Added TAP adapter: ' + [regex]::Escape($name) + ' \('
    $found = $false
    foreach ($line in $output) {
        if ($line -match $expected) {
            $found = $true
        }
    }
    if (-not $found) {
        throw ("htap.{0} add did not report the new adapter {1}" -f $Script, $name)
    }
    return $name
}

function Remove-TestTap {
    param([ValidateSet('bat', 'ps1')][string]$Script, [string]$Name)
    $output = @(Invoke-Htap -Script $Script -Arguments @('del', $Name))
    $after = @(Get-TapNames)
    if (@($after) -contains $Name) {
        throw ("htap.{0} del {1} left the adapter behind" -f $Script, $Name)
    }
    $expected = 'Deleted TAP adapter: ' + [regex]::Escape($Name)
    $found = $false
    foreach ($line in $output) {
        if ($line -match $expected) {
            $found = $true
        }
    }
    if (-not $found) {
        throw ("htap.{0} del {1} did not report success" -f $Script, $Name)
    }
}

$baseline = @(Get-TapNames)
Write-Host ("Baseline TAP adapters ({0}): {1}" -f $baseline.Count, ($baseline -join ', '))

Write-Host '-- Test htap.bat add/delete --'
$batAdded = Add-TestTap -Script 'bat' -Before $baseline
Remove-TestTap -Script 'bat' -Name $batAdded
$afterBat = @(Get-TapNames)
if (-not (Test-SameNameSet -Left $baseline -Right $afterBat)) {
    throw 'Baseline TAP set was not restored after testing htap.bat.'
}

Write-Host '-- Test htap.ps1 add/delete --'
$ps1Added = Add-TestTap -Script 'ps1' -Before $baseline
Remove-TestTap -Script 'ps1' -Name $ps1Added
$afterPs1 = @(Get-TapNames)
if (-not (Test-SameNameSet -Left $baseline -Right $afterPs1)) {
    throw 'Baseline TAP set was not restored after testing htap.ps1.'
}

Write-Host '-- Add four TAP adapters to leave behind --'
$current = @(Get-TapNames)
$finalNames = @()
for ($i = 0; $i -lt 4; $i++) {
    $script = @('bat', 'ps1')[$i % 2]
    $added = Add-TestTap -Script $script -Before $current
    $finalNames += $added
    $current = @(Get-TapNames)
}

$finalNew = @(Get-NewNames -Before $baseline -After $current)
$missingBaseline = @($baseline | Where-Object { @($current) -notcontains $_ })
if ($finalNew.Count -ne 4 -or $missingBaseline.Count -ne 0) {
    throw ("Expected four new TAP adapters and no missing baseline adapters; new={0}, missing={1}" -f $finalNew.Count, $missingBaseline.Count)
}
if ($finalNames.Count -ne 4) {
    throw ("Expected to collect four final TAP names, got {0}" -f $finalNames.Count)
}

Write-Host ("Final new TAP adapters: {0}" -f ($finalNew -join ', '))
Write-Host ("PASS: htap.bat and htap.ps1 add/delete tested; four new TAP adapters left for Windows {0}." -f $Architecture)

if ($env:GITHUB_STEP_SUMMARY) {
    $summary = @(
        "### windows-msvc ($Architecture)",
        "- Tested ``drv/win32/htap.bat`` and ``drv/win32/htap.ps1`` add/delete.",
        "- Left four newly added TAP adapters: $($finalNew -join ', ')"
    )
    Add-Content -Path $env:GITHUB_STEP_SUMMARY -Value $summary
}
