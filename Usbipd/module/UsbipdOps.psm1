Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'BusIdArgs.psm1') -Force

function Get-UsbipdStateDevices {
    [CmdletBinding()]
    param()

    $rawState = usbipd state 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to query 'usbipd state' (exit code $LASTEXITCODE): $($rawState -join [Environment]::NewLine)"
    }

    $jsonText = ($rawState | Where-Object { $_ -is [string] }) -join [Environment]::NewLine
    if ([string]::IsNullOrWhiteSpace($jsonText)) {
        return @()
    }

    $stateObj = $jsonText | ConvertFrom-Json -ErrorAction Stop
    return @($stateObj.Devices)
}

function Get-BoundBusIds {
    [CmdletBinding()]
    param()

    $devices = Get-UsbipdStateDevices
    return @(
        foreach ($dev in $devices) {
            if (
                -not [string]::IsNullOrWhiteSpace([string]$dev.BusId) -and
                -not [string]::IsNullOrWhiteSpace([string]$dev.PersistedGuid)
            ) {
                [string]$dev.BusId
            }
        }
    )
}

function Get-UnboundBusIds {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string[]]$TargetBusIds
    )

    $boundIds = @(Get-BoundBusIds)

    return @(
        foreach ($id in $TargetBusIds) {
            if (-not [string]::IsNullOrWhiteSpace($id) -and ($boundIds -notcontains $id)) {
                [string]$id
            }
        }
    )
}

function Ensure-Bound {
    [CmdletBinding()]
    param(
        [string[]]$BusId,
        [string]$ConfigFile
    )

    $ids = @($BusId)
    $unbound = @(Get-UnboundBusIds -TargetBusIds $ids)

    if ($unbound.Count -gt 0) {
        Usbipd-Bind -BusId $unbound
    }
}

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
    $ids = @(Get-BusIdArray -BusId $BusId -ConfigFile $ConfigFile)
    Ensure-Bound -BusId $ids
    foreach ($id in $ids) {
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


function Get-UsbipdBusIdByInstanceId {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string]$InstanceId
    )
    Write-Host "[Get-UsbipdBusIdByInstanceId] InstanceId: $InstanceId"
    $devices = Get-UsbipdStateDevices
    $matches = @(
        $devices | Where-Object {
            -not [string]::IsNullOrWhiteSpace($_.BusId) -and
            ($_.InstanceId -ieq $InstanceId)
        }
    )

    $matches | Format-List *

    switch ($matches.Count) {
        0 { return $null }
        1 { return [string]$matches[0].BusId }
        Default {
            $busIds = ($matches | ForEach-Object { $_.BusId }) -join ', '
            throw "Expected a unique usbipd match for InstanceId '$InstanceId', but found $($matches.Count) matching BusIds: $busIds."
        }
    }
}


function Get-DiskPnpDevice {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateRange(0, [int]::MaxValue)]
        [int]$Number
    )

    $null = Get-Disk -Number $Number -ErrorAction Stop

    $cimDisk = Get-CimInstance -ClassName Win32_DiskDrive -Filter "Index = $Number" -ErrorAction Stop
    if ($cimDisk -and -not [string]::IsNullOrWhiteSpace($cimDisk.PNPDeviceID)) {
        $pnpMatches = @(
            Get-PnpDevice -InstanceId $cimDisk.PNPDeviceID -ErrorAction Stop
        )

        switch ($pnpMatches.Count) {
            1 { return $pnpMatches[0] }
            { $_ -gt 1 } {
                throw "Expected a unique PnP device for Disk Number $Number ('InstanceId' '$($cimDisk.PNPDeviceID)'), but found $($pnpMatches.Count)."
            }
        }
    }

    throw "Could not resolve a unique PnP device for Disk Number $Number."
}

function Get-DiskInstanceIdByNumber {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateRange(0, [int]::MaxValue)]
        [int]$Number
    )

    $pnpDevice = Get-DiskPnpDevice -Number $Number
    return [string]$pnpDevice.InstanceId
}


Export-ModuleMember -Function Usbipd-Bind, Usbipd-Unbind, Usbipd-Attach, Usbipd-Detach,Get-UsbipdStateDevices,Get-BoundBusIds, Get-UsbipdBusIdByInstanceId, Get-DiskInstanceIdByNumber