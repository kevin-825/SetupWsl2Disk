function Test-IsRemovableDevice {
    param([Parameter(Mandatory)] [int]$DiskNumber)

    $disk = Get-Disk -Number $DiskNumber -ErrorAction Stop
    $cim  = Get-CimInstance Win32_DiskDrive | Where-Object Index -eq $DiskNumber
    if (-not $cim) { return $false }

    # Check PnP removal policy (3 = ExpectSurpriseRemoval, 2 = ExpectOrderlyRemoval)
    $pol = Get-PnpDeviceProperty -InstanceId $cim.PNPDeviceID `
        -KeyName '{a45c254e-df1c-4efd-8020-67d146a850e0} 25' -ErrorAction SilentlyContinue

    if ($pol -and $pol.Data -in 2, 3) {
        return $true
    }

    # Check PnP capabilities bit 0x02 (CM_DEVCAP_REMOVABLE)
    $cap = Get-PnpDeviceProperty -InstanceId $cim.PNPDeviceID `
        -KeyName '{10439460-0e0e-4687-96c6-a886b6819514} 10' -ErrorAction SilentlyContinue

    if ($cap -and ($cap.Data -is [int]) -and ([bool]($cap.Data -band 0x00000002))) {
        return $true
    }

    return ($cim.MediaType -eq 'Removable Media')
}

function Ensure-NativeUsbTree {
    if (-not ('NativeUsbTree' -as [type])) {
        Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;

public class NativeUsbTree {
    public const int CR_SUCCESS = 0x00000000;
    public const int MAX_DEVICE_ID_LEN = 200;

    [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)]
    public static extern int CM_Locate_DevNodeW(out uint pdnDevInst, string pDeviceID, int ulFlags);

    [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)]
    public static extern int CM_Get_Parent(out uint pdnDevInst, uint dnDevInst, int ulFlags);

    [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)]
    public static extern int CM_Get_Device_IDW(uint dnDevInst, StringBuilder Buffer, int BufferLen, int ulFlags);

    public static string GetParentDeviceId(string instanceId) {
        uint devInst, parentInst;
        if (CM_Locate_DevNodeW(out devInst, instanceId, 0) != CR_SUCCESS) return null;
        if (CM_Get_Parent(out parentInst, devInst, 0) != CR_SUCCESS) return null;

        StringBuilder sb = new StringBuilder(MAX_DEVICE_ID_LEN);
        if (CM_Get_Device_IDW(parentInst, sb, sb.Capacity, 0) != CR_SUCCESS) return null;
        return sb.ToString();
    }
}
"@
    }
}

function Get-ParentUsbVidPid {
    param([Parameter(Mandatory)] [int]$DiskNumber)

    Ensure-NativeUsbTree

    $cim = Get-CimInstance Win32_DiskDrive -ErrorAction Stop | Where-Object Index -eq $DiskNumber
    if (-not $cim -or -not $cim.PNPDeviceID) { return $null }

    $currentId = $cim.PNPDeviceID
    for ($depth = 0; $depth -lt 8 -and $currentId; $depth++) {
        if ($currentId -match '^USB\\VID_([0-9A-Fa-f]{4})&PID_([0-9A-Fa-f]{4})') {
            return "{0}:{1}" -f $Matches[1].ToLower(), $Matches[2].ToLower()
        }
        $currentId = [NativeUsbTree]::GetParentDeviceId($currentId)
    }

    return $null
}

function Find-UsbipdBusIdByVidPid {
    param([Parameter(Mandatory)] [string]$VidPid)

    $target = $VidPid.ToLower()
    foreach ($line in (usbipd.exe list 2>$null)) {
        if ($line -match '^\s*(\d+-\d+)\s+([0-9a-fA-F]{4}:[0-9a-fA-F]{4})\s+') {
            if ($Matches[2].ToLower() -eq $target) {
                return $Matches[1]
            }
        }
    }

    return $null
}

function Get-UsbipdBusIdForDisk {
    param([Parameter(Mandatory)] [int]$DiskNumber)

    $vidPid = Get-ParentUsbVidPid -DiskNumber $DiskNumber
    if (-not $vidPid) { return $null }

    return Find-UsbipdBusIdByVidPid -VidPid $vidPid
}