$modulePath = Join-Path $PSScriptRoot "modules\core.psm1"
Import-Module $modulePath -Force

Import-Module .\modules\core_config.psm1 -Force
Import-Module .\modules\core_basic.psm1 -Force

Test-IsRemovableDevice -DiskNumber 6
Test-IsRemovableDevice -DiskNumber 7
Test-IsRemovableDevice -DiskNumber 8


Get-UsbipdBusIdForDisk -DiskNumber 6
Get-UsbipdBusIdForDisk -DiskNumber 7
Get-UsbipdBusIdForDisk -DiskNumber 8


function Show-DiskPnpDiagnostics {
    param([Parameter(Mandatory)] [int[]]$DiskNumbers)

    foreach ($num in $DiskNumbers) {
        $cim = Get-CimInstance Win32_DiskDrive | Where-Object Index -eq $num
        $pnp = Get-PnpDevice -InstanceId $cim.PNPDeviceID -ErrorAction SilentlyContinue
        $cap = Get-PnpDeviceProperty -InstanceId $cim.PNPDeviceID -KeyName '{10439460-0e0e-4687-96c6-a886b6819514} 10' -ErrorAction SilentlyContinue
        $pol = Get-PnpDeviceProperty -InstanceId $cim.PNPDeviceID -KeyName '{a45c254e-df1c-4efd-8020-67d146a850e0} 25' -ErrorAction SilentlyContinue
        $parent = Get-PnpDeviceProperty -InstanceId $cim.PNPDeviceID -KeyName '{4340a6c5-93fa-4706-972c-7b648008a3a7} 8' -ErrorAction SilentlyContinue

        [PSCustomObject]@{
            Disk       = $num
            BusType    = (Get-Disk -Number $num).BusType
            MediaType  = $cim.MediaType
            CapHex     = if ($cap.Data) { '0x{0:X8}' -f [int]$cap.Data } else { $null }
            RemovalPol = $pol.Data
            ParentId   = $parent.Data
            PnpId      = $cim.PNPDeviceID
        }
    }
}

Show-DiskPnpDiagnostics -DiskNumbers 6, 7, 8 | Format-Table -AutoSize
