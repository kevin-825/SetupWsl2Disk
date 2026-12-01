#Requires -Version 5.1
Import-Module (Join-Path $PSScriptRoot 'UsbipdOps.psm1') -Force

function Select-UniqueBusId {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Devices,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$MatchContext
    )

    $validDevices = @(
        $Devices | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_.BusId) }
    )

    switch ($validDevices.Count) {
        0 { return $null }
        1 { return [string]$validDevices[0].BusId }
        Default {
            $busIds = ($validDevices | ForEach-Object { [string]$_.BusId }) -join ', '
            throw "Expected a unique usbipd BusId for $MatchContext, but found $($validDevices.Count) matches: $busIds."
        }
    }
}

function Get-UsbipdBusIdByInstanceId {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string]$InstanceId
    )

    $devices = Get-UsbipdStateDevices
    $matches = @(
        $devices | Where-Object { $_.InstanceId -ieq $InstanceId }
    )

    return Select-UniqueBusId -Devices $matches -MatchContext "InstanceId '$InstanceId'"
}

function Get-UsbipdBusIdBySerial {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string]$Serial
    )

    $trimmedSerial = $Serial.Trim()
    $devices = Get-UsbipdStateDevices
    $escapedSerial = [regex]::Escape($trimmedSerial)

    $matches = @(
        $devices | Where-Object { $_.InstanceId -match "\\$escapedSerial$" }
    )

    return Select-UniqueBusId -Devices $matches -MatchContext "Serial '$trimmedSerial'"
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
        [Parameter(Mandatory = $true)]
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

function Get-DiskPnpDevice {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateRange(0, [int]::MaxValue)]
        [int]$Number
    )

    $null = Get-Disk -Number $Number -ErrorAction Stop

    $cimDisk = Get-CimInstance -ClassName Win32_DiskDrive -Filter "Index = $Number" -ErrorAction Stop
    if (-not $cimDisk -or [string]::IsNullOrWhiteSpace([string]$cimDisk.PNPDeviceID)) {
        throw "Could not resolve a Win32_DiskDrive PNPDeviceID for Disk Number $Number."
    }

    $pnpMatches = @(
        Get-PnpDevice -InstanceId ([string]$cimDisk.PNPDeviceID) -ErrorAction Stop
    )

    switch ($pnpMatches.Count) {
        1 { return $pnpMatches[0] }
        0 { throw "No PnP device found for Disk Number $Number ('PNPDeviceID' '$($cimDisk.PNPDeviceID)')." }
        Default {
            throw "Expected a unique PnP device for Disk Number $Number ('PNPDeviceID' '$($cimDisk.PNPDeviceID)'), but found $($pnpMatches.Count)."
        }
    }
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

function Get-ParentPnpInstanceId {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$InstanceId
    )

    $prop = Get-PnpDeviceProperty -InstanceId $InstanceId -KeyName 'DEVPKEY_Device_Parent' -ErrorAction SilentlyContinue
    if ($prop -and -not [string]::IsNullOrWhiteSpace([string]$prop.Data)) {
        return [string]$prop.Data
    }

    return $null
}

function Get-UsbSerialFromStorageInstanceId {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$StorageInstanceId
    )

    # Example: USBSTOR\DISK&VEN_SANDISK&PROD_SANDISK_3.2_GEN1&REV_DL17\A2003A367AF2FC20&0
    $leaf = ($StorageInstanceId -split '\\')[-1]
    if ([string]::IsNullOrWhiteSpace($leaf)) {
        return $null
    }

    $serial = ($leaf -split '&')[0]
    if ([string]::IsNullOrWhiteSpace($serial)) {
        return $null
    }

    return $serial
}

function Resolve-BusIdFromPnPParentChain {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$StartInstanceId,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Devices
    )

    $currentId = $StartInstanceId
    $visited = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    while (-not [string]::IsNullOrWhiteSpace($currentId) -and $visited.Add($currentId)) {
        $parentId = Get-ParentPnpInstanceId -InstanceId $currentId
        if ([string]::IsNullOrWhiteSpace($parentId)) {
            break
        }

        $parentMatches = @(
            $Devices | Where-Object { $_.InstanceId -ieq $parentId }
        )

        $resolvedBusId = Select-UniqueBusId -Devices $parentMatches -MatchContext "parent InstanceId '$parentId'"
        if (-not [string]::IsNullOrWhiteSpace($resolvedBusId)) {
            return $resolvedBusId
        }

        $currentId = $parentId
    }

    return $null
}

function Get-UsbipdBusIdByDiskNumber {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateRange(0, [int]::MaxValue)]
        [int]$DiskNumber
    )

    $storageInstanceId = Get-DiskInstanceIdByNumber -Number $DiskNumber
    $devices = Get-UsbipdStateDevices

    # 1. Primary: walk PnP parent chain to find matching USB InstanceId in usbipd state
    $busId = Resolve-BusIdFromPnPParentChain -StartInstanceId $storageInstanceId -Devices $devices
    if (-not [string]::IsNullOrWhiteSpace($busId)) {
        return $busId
    }

    # 2. Fallback: match USB serial suffix in usbipd state InstanceId
    $serial = Get-UsbSerialFromStorageInstanceId -StorageInstanceId $storageInstanceId
    if (-not [string]::IsNullOrWhiteSpace($serial)) {
        $escapedSerial = [regex]::Escape($serial)
        $serialMatches = @(
            $devices | Where-Object { $_.InstanceId -match "\\$escapedSerial$" }
        )
        return Select-UniqueBusId -Devices $serialMatches -MatchContext "USB serial '$serial' from Disk $DiskNumber"
    }

    return $null
}

Export-ModuleMember -Function @(
    'Get-UsbipdBusIdByInstanceId',
    'Get-UsbipdBusIdBySerial',
    'Get-DiskPnpDevice',
    'Get-DiskInstanceIdByNumber',
    'Get-ParentPnpInstanceId',
    'Get-UsbSerialFromStorageInstanceId',
    'Get-UsbipdBusIdByDiskNumber'
)