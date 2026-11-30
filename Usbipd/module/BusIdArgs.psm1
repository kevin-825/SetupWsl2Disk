Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-BusIdArray {
    [CmdletBinding()]
    param(
        [string[]]$BusId,
        [string]$ConfigFile
    )

    if ($BusId -and $BusId.Count -gt 0) {
        return @($BusId | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
    }

    $candidates = if ($ConfigFile) {
        @($ConfigFile)
    }
    else {
        @(
            (Join-Path $PSScriptRoot 'busids.json'),
            (Join-Path $PSScriptRoot 'busids.txt')
        )
    }

    $path = $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $path) {
        throw "No -BusId passed and no config file found."
    }

    if ([System.IO.Path]::GetExtension($path).ToLowerInvariant() -eq '.json') {
        $data = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
        $items = if ($data -is [System.Array]) { $data } else { $data.busIds }
        return @($items | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
    }

    $lines = Get-Content -LiteralPath $path | ForEach-Object { ($_ -replace '#.*$', '').Trim() } | Where-Object { $_ }
    return @($lines -split '[\s,]+' | Where-Object { $_ })
}

Export-ModuleMember -Function Get-BusIdArray