# htap.ps1 - PowerShell equivalent of htap.bat.
# Manage TAP-Windows adapters named htap0, htap1, ...
# Usage: powershell.exe -ExecutionPolicy Bypass -File .\htap.ps1 <command> [...]
# Tested with Windows PowerShell 5.1 and PowerShell 7.

$ErrorActionPreference = 'Stop'

$scriptPath = $MyInvocation.MyCommand.Path
if (-not $scriptPath) { $scriptPath = $MyInvocation.MyCommand.Definition }
if (-not $scriptPath) { $scriptPath = $PSCommandPath }
if ($scriptPath) {
    $script:Root = Split-Path -Parent $scriptPath
} else {
    $script:Root = (Get-Location).Path
}
$script:NetKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Network\{4D36E972-E325-11CE-BFC1-08002BE10318}'
$script:ToolPath = $null
$script:InfPath = $null
$script:NetshExe = 'netsh.exe'
if ($env:SystemRoot) {
    $candidateNetsh = Join-Path $env:SystemRoot 'System32\netsh.exe'
    if (Test-Path -LiteralPath $candidateNetsh) { $script:NetshExe = $candidateNetsh }
}

function Write-Stderr {
    param([string]$Message)
    [Console]::Error.WriteLine($Message)
}

function Stop-Htap {
    param([string]$Message)
    Write-Stderr ('[htap] ERROR: ' + $Message)
    throw 'HTAP_REPORTED'
}

function Write-NativeOutput {
    param($Lines)
    foreach ($line in @($Lines)) {
        if ($null -ne $line) { Write-Stderr ([string]$line) }
    }
}

function Show-Usage {
    Write-Output 'Usage:'
    Write-Output '  htap.ps1 add [N]     Add a TAP adapter as htapN. With no N, use the first free index.'
    Write-Output '  htap.ps1 del NAME    Delete htapN. NAME can be named htapN or just the index N.'
    Write-Output '  htap.ps1 list        List all TAP-Windows adapters and their instance IDs.'
    Write-Output '  htap.ps1 help        Show this help.'
    Write-Output ''
    Write-Output 'Adding and deleting require Administrator privileges.'
}

function Test-IsAdministrator {
    try {
        $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object System.Security.Principal.WindowsPrincipal -ArgumentList $identity
        return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

function Invoke-Native {
    param([string]$FilePath, [string[]]$Arguments)
    $oldPref = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $rawOutput = & $FilePath @Arguments 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $oldPref
    }
    $stdOutput = @()
    $errOutput = @()
    foreach ($item in @($rawOutput)) {
        if ($null -eq $item) { continue }
        if ($item -is [System.Management.Automation.ErrorRecord] -or $item -is [System.Management.Automation.RemoteException]) {
            $errOutput += [string]$item
        } else {
            $stdOutput += [string]$item
        }
    }
    return @{ Output = $stdOutput; ErrorOutput = $errOutput; ExitCode = $exitCode }
}

function Resolve-Tool {
    $arch = $env:PROCESSOR_ARCHITECTURE
    if ($env:PROCESSOR_ARCHITEW6432) { $arch = $env:PROCESSOR_ARCHITEW6432 }
    if ($arch -ieq 'AMD64') {
        $arch = 'amd64'
    } elseif ($arch -ieq 'ARM64') {
        $arch = 'arm64'
    } elseif ($arch -ieq 'x86') {
        $arch = 'i386'
    } else {
        Stop-Htap ('Unsupported processor architecture: ' + [string]$arch)
    }

    $osMajor = [Environment]::OSVersion.Version.Major
    if ($osMajor -ge 10) {
        $script:ToolPath = $script:Root + '\dist.win10\' + $arch + '\devcon.exe'
        $script:InfPath = $script:Root + '\dist.win10\' + $arch + '\OemVista.inf'
    } else {
        $script:ToolPath = $script:Root + '\dist.win7\' + $arch + '\tapinstall.exe'
        $script:InfPath = $script:Root + '\dist.win7\' + $arch + '\OemVista.inf'
    }

    if (-not (Test-Path -LiteralPath $script:ToolPath)) {
        Write-Stderr '[htap] ERROR: Required driver files are missing for this platform.'
        Write-Stderr ('[htap]        Tool: ' + $script:ToolPath)
        Write-Stderr ('[htap]        INF : ' + $script:InfPath)
        throw 'HTAP_REPORTED'
    }
    if (-not (Test-Path -LiteralPath $script:InfPath)) {
        Write-Stderr '[htap] ERROR: Required driver files are missing for this platform.'
        Write-Stderr ('[htap]        Tool: ' + $script:ToolPath)
        Write-Stderr ('[htap]        INF : ' + $script:InfPath)
        throw 'HTAP_REPORTED'
    }
}

function Get-TapInstanceIds {
    $result = Invoke-Native -FilePath $script:ToolPath -Arguments @('find', '*tap0901*')
    if ($result.ExitCode -ne 0) {
        Write-Stderr ('[htap] ERROR: Failed to enumerate TAP adapters (tool exit code ' + $result.ExitCode + ').')
        Write-NativeOutput $result.ErrorOutput
        throw 'HTAP_REPORTED'
    }

    $ids = @()
    foreach ($line in @($result.Output)) {
        if ($null -eq $line) { continue }
        $text = [string]$line
        if ($text -match '^(ROOT\S*)') { $ids += $Matches[1] }
    }
    return $ids
}

function Get-ConnectionName {
    param([string]$InstanceId)
    if (-not $InstanceId) { return $null }

    $enumKey = 'HKLM:\SYSTEM\CurrentControlSet\Enum\' + $InstanceId
    $driverProp = Get-ItemProperty -Path $enumKey -Name Driver -ErrorAction SilentlyContinue
    if ($null -eq $driverProp) { return $null }
    $driver = [string]$driverProp.Driver
    if (-not $driver) { return $null }

    $classKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\' + $driver
    $guidProp = Get-ItemProperty -Path $classKey -Name NetCfgInstanceId -ErrorAction SilentlyContinue
    if ($null -eq $guidProp) { return $null }
    $guid = [string]$guidProp.NetCfgInstanceId
    if (-not $guid) { return $null }

    $connKey = $script:NetKey + '\' + $guid + '\Connection'
    $nameProp = Get-ItemProperty -Path $connKey -Name Name -ErrorAction SilentlyContinue
    if ($null -eq $nameProp) { return $null }
    $name = [string]$nameProp.Name
    if (-not $name) { return $null }
    return $name
}

function Test-AdapterNameInUse {
    param([string]$AdapterName)
    $keys = @(Get-ChildItem -Path $script:NetKey -ErrorAction SilentlyContinue)
    foreach ($key in $keys) {
        $props = Get-ItemProperty -Path (Join-Path $key.PSPath 'Connection') -Name Name -ErrorAction SilentlyContinue
        if ($null -ne $props -and $null -ne $props.Name) {
            if (([string]$props.Name) -ieq $AdapterName) { return $true }
        }
    }
    return $false
}

function ConvertTo-HtapName {
    param([string]$Value)
    if ([string]::IsNullOrEmpty($Value)) { return $null }

    $digits = $null
    if ($Value -match '^[0-9]+\z') {
        $digits = $Value
    } elseif ($Value -match '^htap([0-9]+)\z') {
        $digits = $Matches[1]
    } else {
        return $null
    }
    if ($digits.Length -gt 1 -and $digits.StartsWith('0')) { return $null }
    return 'htap' + $digits
}

function Get-FreeAdapterName {
    $index = 0
    while ($true) {
        $candidate = 'htap' + $index
        if (-not (Test-AdapterNameInUse -AdapterName $candidate)) { return $candidate }
        $index = $index + 1
    }
}

function Get-NewTapIds {
    param([string[]]$Before)
    $beforeIds = @($Before)
    $newIds = @()
    foreach ($id in @(Get-TapInstanceIds)) {
        $seen = $false
        foreach ($oldId in $beforeIds) {
            if ($id -ieq $oldId) { $seen = $true; break }
        }
        if (-not $seen) { $newIds += $id }
    }
    return $newIds
}

function Wait-NewTap {
    param([string[]]$Before)
    $tries = 0
    while ($true) {
        $newIds = @(Get-NewTapIds -Before $Before)
        if ($newIds.Count -gt 0) { return $newIds }
        if ($tries -ge 30) { break }
        $tries = $tries + 1
        Start-Sleep -Seconds 1
    }
    Start-Sleep -Seconds 1
    return @(Get-NewTapIds -Before $Before)
}

function Remove-NewInstances {
    param([string[]]$Before)
    try {
        $newIds = @(Get-NewTapIds -Before $Before)
    } catch {
        return $false
    }
    foreach ($id in $newIds) {
        [void](Invoke-Native -FilePath $script:ToolPath -Arguments @('remove', ('@' + $id)))
    }
    try {
        $remaining = @(Get-NewTapIds -Before $Before)
    } catch {
        return $false
    }
    if ($remaining.Count -gt 0) { return $false }
    return $true
}

function Rename-NewTap {
    param([string]$InstanceId, [string]$NewName)
    $tries = 0
    while ($true) {
        $oldName = Get-ConnectionName -InstanceId $InstanceId
        if ($oldName -and ($oldName.EndsWith('\') -or $oldName -match '["\x00-\x1F]')) { return $false }
        if ($oldName) {
            $setResult = Invoke-Native -FilePath $script:NetshExe -Arguments @('interface', 'set', 'interface', ('name=' + $oldName), ('newname=' + $NewName))
            if ($setResult.ExitCode -eq 0) {
                $nowName = Get-ConnectionName -InstanceId $InstanceId
                if ($nowName -and $nowName -ieq $NewName) { return $true }
                $showResult = Invoke-Native -FilePath $script:NetshExe -Arguments @('interface', 'show', 'interface', ('name=' + $NewName))
                if ($showResult.ExitCode -eq 0) { return $true }
            }
        }
        if ($tries -ge 30) { return $false }
        $tries = $tries + 1
        Start-Sleep -Seconds 1
    }
}

# --- entry point ---
try {
    $cliArgs = @($args)
    if ($cliArgs.Count -eq 0) {
        Show-Usage
        exit 1
    }
    $command = [string]$cliArgs[0]

    if ($command -eq 'help' -or $command -eq '--help' -or $command -eq '-h' -or $command -eq '/?') {
        Show-Usage
        exit 0
    }

    if ($command -eq 'list') {
        if ($cliArgs.Count -gt 1) {
            Show-Usage
            exit 1
        }
        Resolve-Tool
        $ids = @(Get-TapInstanceIds)
        Write-Output "NAME`tINSTANCE_ID"
        $count = 0
        foreach ($id in $ids) {
            $name = Get-ConnectionName -InstanceId $id
            if (-not $name) { $name = '(unnamed)' }
            if ($name -match '^htap(0|[1-9][0-9]*)\z') {
                $displayName = $name
            } else {
                $displayName = '"' + $name + '"'
            }
            Write-Output ($displayName + "`t" + $id)
            $count = $count + 1
        }
        if ($count -eq 0) { Write-Output '[htap] No TAP-Windows adapters found.' }
        exit 0
    }

    if ($command -eq 'add') {
        if ($cliArgs.Count -gt 2) {
            Show-Usage
            exit 1
        }
        $requested = $null
        if ($cliArgs.Count -eq 2) {
            $requested = ConvertTo-HtapName -Value ([string]$cliArgs[1])
            if ($null -eq $requested) {
                Stop-Htap ('Invalid adapter name "' + [string]$cliArgs[1] + '". Use htapN or N, where N is 0 or a positive integer without leading zeros.')
            }
        }
        if (-not (Test-IsAdministrator)) {
            Stop-Htap 'Administrator privileges are required. Run this from an elevated command prompt.'
        }
        Resolve-Tool
        if ($cliArgs.Count -eq 2) {
            if (Test-AdapterNameInUse -AdapterName $requested) {
                Stop-Htap ('Adapter name ' + $requested + ' is already in use.')
            }
            $target = $requested
        } else {
            $target = Get-FreeAdapterName
        }

        $before = @(Get-TapInstanceIds)
        $install = Invoke-Native -FilePath $script:ToolPath -Arguments @('install', $script:InfPath, 'root\tap0901')
        $installRc = $install.ExitCode
        if ($installRc -ne 0 -and $installRc -ne 1) {
            Write-Stderr '[htap] ERROR: Failed to add the TAP adapter.'
            Write-NativeOutput $install.Output
            Write-NativeOutput $install.ErrorOutput
            $cleaned = Remove-NewInstances -Before $before
            if (-not $cleaned) {
                Write-Stderr '[htap] WARNING: The failed install left a TAP adapter behind or its state could not be verified. Check Device Manager.'
            }
            exit 1
        }

        try {
            $newIds = @(Wait-NewTap -Before $before)
        } catch {
            if ($_.Exception.Message -eq 'HTAP_REPORTED') {
                Write-Stderr '[htap] ERROR: Failed to enumerate TAP adapters after installation.'
                $cleaned = Remove-NewInstances -Before $before
                if (-not $cleaned) {
                    Write-Stderr '[htap] WARNING: The new TAP adapter may have been left behind. Check Device Manager.'
                }
            }
            throw
        }

        if ($newIds.Count -gt 1) {
            Write-Stderr '[htap] ERROR: More than one new TAP adapter appeared after installation; refusing to remove them automatically.'
            exit 1
        }
        if ($newIds.Count -eq 0) {
            Write-Stderr '[htap] ERROR: The adapter was installed but its device instance was not found.'
            $cleaned = Remove-NewInstances -Before $before
            if ($cleaned) {
                Write-Stderr '[htap] WARNING: Check Device Manager to make sure no unnamed TAP adapter was left behind.'
            } else {
                Write-Stderr '[htap] WARNING: Could not verify cleanup of the new TAP adapter. Check Device Manager.'
            }
            exit 1
        }

        $newId = [string]$newIds[0]
        if (-not (Rename-NewTap -InstanceId $newId -NewName $target)) {
            Write-Stderr ('[htap] ERROR: Failed to name the new adapter ' + $target + '.')
            $rollback = Invoke-Native -FilePath $script:ToolPath -Arguments @('remove', ('@' + $newId))
            if ($rollback.ExitCode -eq 1) {
                Write-Output ('[htap] NOTE: Windows accepted removal of the unnamed adapter ' + $newId + ', but reported that a reboot is required.')
                exit 1
            }
            $leftover = $false
            try {
                $remaining = @(Get-TapInstanceIds)
                foreach ($rid in $remaining) {
                    if ($rid -ieq $newId) { $leftover = $true; break }
                }
            } catch {
                $leftover = $true
            }
            if ($leftover) {
                Write-Stderr ('[htap] WARNING: Could not remove the unnamed adapter ' + $newId + '.')
            }
            exit 1
        }

        Write-Output ('[htap] Added TAP adapter: ' + $target + ' (' + $newId + ')')
        if ($installRc -eq 1) { Write-Output '[htap] NOTE: Windows reported that a reboot is required.' }
        exit 0
    }

    if ($command -eq 'del' -or $command -eq 'delete' -or $command -eq 'remove') {
        if ($cliArgs.Count -ne 2) {
            Show-Usage
            exit 1
        }
        $target = ConvertTo-HtapName -Value ([string]$cliArgs[1])
        if ($null -eq $target) {
            Stop-Htap ('Invalid adapter name "' + [string]$cliArgs[1] + '". Use htapN or N, where N is 0 or a positive integer without leading zeros.')
        }
        if (-not (Test-IsAdministrator)) {
            Stop-Htap 'Administrator privileges are required. Run this from an elevated command prompt.'
        }
        Resolve-Tool
        $ids = @(Get-TapInstanceIds)
        $targetId = $null
        foreach ($id in $ids) {
            $name = Get-ConnectionName -InstanceId $id
            if ($name -and $name -ieq $target) {
                $targetId = $id
                break
            }
        }
        if ($null -eq $targetId) {
            Stop-Htap ('TAP adapter ' + $target + ' was not found.')
        }

        $remove = Invoke-Native -FilePath $script:ToolPath -Arguments @('remove', ('@' + $targetId))
        $removeRc = $remove.ExitCode
        if ($removeRc -ne 0 -and $removeRc -ne 1) {
            Write-Stderr ('[htap] ERROR: Failed to delete TAP adapter ' + $target + ' (' + $targetId + ').')
            Write-NativeOutput $remove.Output
            Write-NativeOutput $remove.ErrorOutput
            throw 'HTAP_REPORTED'
        }

        $after = @(Get-TapInstanceIds)
        $stillPresent = $false
        foreach ($id in $after) {
            if ($id -ieq $targetId) { $stillPresent = $true; break }
        }
        if ($stillPresent) {
            if ($removeRc -eq 1) {
                Write-Output '[htap] NOTE: Windows accepted the removal but reported that a reboot is required.'
                Write-Output ('[htap] Deleted TAP adapter: ' + $target + ' (' + $targetId + ') - pending reboot')
                exit 0
            }
            Stop-Htap ('TAP adapter ' + $target + ' (' + $targetId + ') is still present after removal.')
        }
        if ($removeRc -eq 1) { Write-Output '[htap] NOTE: Windows reported that a reboot is required.' }
        Write-Output ('[htap] Deleted TAP adapter: ' + $target + ' (' + $targetId + ')')
        exit 0
    }

    Show-Usage
    exit 1
} catch {
    if ($_.Exception.Message -ne 'HTAP_REPORTED') {
        Write-Stderr ('[htap] ERROR: ' + $_.Exception.Message)
    }
    exit 1
}
