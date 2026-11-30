

[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('1', '2', '3')]
    [string]$Mode = '1'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:UsbCapturePath = $(Join-Path $PSScriptRoot "captured-logs\FILE.pcapng")
Write-Host "UsbCapturePath:$UsbCapturePath"
function Ensure-CaptureDirectory {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string]$FilePath)

    $dir = Split-Path -Path $FilePath -Parent
    if (-not [string]::IsNullOrWhiteSpace($dir) -and -not (Test-Path -LiteralPath $dir)) {
        [void](New-Item -ItemType Directory -Path $dir -Force)
    }
}

function Uspipd-dbg {
    [CmdletBinding()]
    param()

    Write-Host "[INFO] Starting usbipd in debug mode..." -ForegroundColor Yellow
    
    sc.exe stop usbipd
    usbipd server Logging:LogLevel:Default=Trace

}

function Uspipd-dbg-pcap {
    [CmdletBinding()]
    param()

    Write-Host "[INFO] Starting usbipd in debug mode with pcap capture..." -ForegroundColor Yellow
    Ensure-CaptureDirectory -FilePath $script:UsbCapturePath
    sc.exe stop usbipd
    usbipd server Logging:LogLevel:Default=Trace "usbipd:PcapNg:Path=$script:UsbCapturePath" usbipd:PcapNg:SnapLength=128

}

function Uspipd-dbg-stop {
    [CmdletBinding()]
    param()

    Write-Host "[INFO] Stopping running usbipd on console..." -ForegroundColor Yellow
    sc.exe start usbipd
    #check if usbipd is running
    $usbipdProcess = Get-Process -Name usbipd -ErrorAction SilentlyContinue
    if ($usbipdProcess)  {
        Write-Host "[INFO] usbipd is running with PID $($usbipdProcess.Id)." -ForegroundColor Green
    }
    else {
        Write-Host "[WARN] usbipd is not running." -ForegroundColor Yellow
    }

    Get-Process -Name usbipd -ErrorAction SilentlyContinue
}

# default is to start usbipd in debug mode, but can also start with pcap capture 
switch ($Mode) {
    '1' { Uspipd-dbg }
    '2' { Uspipd-dbg-pcap }
    '3' { Uspipd-dbg-stop }
}