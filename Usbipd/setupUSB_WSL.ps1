
[CmdletBinding()]
param(
    [string[]]$BusId = $null,
    [string]$Distribution,
    [switch]$a,
    [switch]$b,
    [switch]$u,
    [switch]$d,
    [switch]$l
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ConfigFile = $(Join-Path -Path $PSScriptRoot -ChildPath 'busids.json')

Import-Module (Join-Path -Path $PSScriptRoot -ChildPath 'module\BusIdArgs.psm1') -Force -DisableNameChecking
Import-Module (Join-Path -Path $PSScriptRoot -ChildPath 'module\UsbipdOps.psm1') -Force -DisableNameChecking
function Assert-Administrator {
    param (
        # Accept the calling script's path explicitly
        [Parameter(Mandatory = $true)]
        [string]$ScriptPath
    )

    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]"Administrator")

    if (-not $isAdmin) {
        Write-Warning "Relaunching script as Administrator..."
        Start-Process powershell "-NoProfile -ExecutionPolicy Bypass -File `"$ScriptPath`"" -Verb RunAs
        exit
    }
}

function Main {
    Assert-Administrator -ScriptPath $PSCommandPath
    $selected = @($a, $b, $u, $d) | Where-Object { $_ }
    if (@($selected).Count -gt 1) {
        throw "Specify only one switch: -a, -b, -u, or -d."
    }
    
    switch ($true) {
        $b {
            Usbipd-Bind -BusId $BusId -ConfigFile $ConfigFile
            break
        }
        $u {
            Usbipd-Unbind -BusId $BusId -ConfigFile $ConfigFile
            break
        }
        $d {
            Usbipd-Detach -BusId $BusId -ConfigFile $ConfigFile
            break
        }
        $l {
            Write-Host ""
            Write-Host ">>>>> Listing USBIPD devices:"
            usbipd.exe list
        }
        default {
            #filter and check if bind already
            Ensure-Bound -BusId $BusId -ConfigFile $ConfigFile
            if ($Distribution) {
                Usbipd-Attach -BusId $BusId -ConfigFile $ConfigFile -Distribution $Distribution
            }
            else {
                Usbipd-Attach -BusId $BusId -ConfigFile $ConfigFile
            }
        }
    }
    # if $l not given 
    if ( -not $l ) {
        Write-Host ""
        Write-Host ">>>>> Listing USBIPD devices:"
        usbipd.exe list
    }
     
}

Main
