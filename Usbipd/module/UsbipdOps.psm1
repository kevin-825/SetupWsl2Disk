Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'BusIdArgs.psm1') -Force

function Usbipd-Bind {
    [CmdletBinding()]
    param(
        [string[]]$BusId,
        [string]$ConfigFile
    )

    foreach ($id in (Get-BusIdArray -BusId $BusId -ConfigFile $ConfigFile)) {
        usbipd bind --busid $id --force
    }
}

function Usbipd-Unbind {
    [CmdletBinding()]
    param(
        [string[]]$BusId,
        [string]$ConfigFile
    )

    foreach ($id in (Get-BusIdArray -BusId $BusId -ConfigFile $ConfigFile)) {
        usbipd unbind --busid $id
    }
}

function Usbipd-Attach {
    [CmdletBinding()]
    param(
        [string[]]$BusId,
        [string]$ConfigFile,
        [string]$Distribution
    )

    foreach ($id in (Get-BusIdArray -BusId $BusId -ConfigFile $ConfigFile)) {
        Write-Host ">>>[Usbipd-Attach] attaching busID:$id"
        if ($Distribution) {
            usbipd attach --wsl $Distribution --busid $id 
        }
        else {
            usbipd attach --wsl --busid $id
        }
    }
}

function Usbipd-Detach {
    [CmdletBinding()]
    param(
        [string[]]$BusId,
        [string]$ConfigFile
    )

    foreach ($id in (Get-BusIdArray -BusId $BusId -ConfigFile $ConfigFile)) {
        usbipd detach --busid $id
    }
}

function Get-UnboundBusIds {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string[]]$TargetBusIds
    )

    $state = (& usbipd state) | ConvertFrom-Json
    $boundIds = @(
        foreach ($dev in @($state.Devices)) {
            if (-not [string]::IsNullOrWhiteSpace([string]$dev.PersistedGuid)) {
                [string]$dev.BusId
            }
        }
    )

    $unbound = @(
        foreach ($id in $TargetBusIds) {
            if ($boundIds -notcontains $id) {
                $id
            }
        }
    )

    return $unbound
}

function Ensure-Bound {
    [CmdletBinding()]
    param(
        [string[]]$BusId,
        [string]$ConfigFile
    )

    $ids = @(Get-BusIdArray -BusId $BusId -ConfigFile $ConfigFile)
    $unbound = @(Get-UnboundBusIds -TargetBusIds $ids)

    if ($unbound.Count -gt 0) {
        Usbipd-Bind -BusId $unbound
    }
}

Export-ModuleMember -Function Usbipd-Bind, Usbipd-Unbind, Usbipd-Attach, Usbipd-Detach, Ensure-Bound