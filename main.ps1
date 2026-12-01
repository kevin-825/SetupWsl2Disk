
Import-Module $(Join-Path $PSScriptRoot "modules\core.psm1") -Force
Import-Module $(Join-Path $PSScriptRoot "modules\core_basic.psm1") -Force
Import-Module $(Join-Path $PSScriptRoot "modules\core_check.psm1") -Force
Import-Module $(Join-Path $PSScriptRoot "modules\core_config.psm1") 
Import-Module $(Join-Path $PSScriptRoot "modules\file_compare.psm1") -Force

$auto_gen_config_file=".confj"
function Main {
    [CmdletBinding()]
    param(
        [Parameter(ValueFromRemainingArguments = $true)]
        [string[]]$f = "conf0.json",
        [switch]$genBashScript,
        [switch]$a
    )

    process {
        wsl --unmount
        Assert-Administrator -ScriptPath $PSCommandPath
        Invoke-WslVhdxAttachmentManager -Action Attach
        Write-Host "[INFO] Starting WSL2 Disk Orchestration..." -ForegroundColor Cyan
        CheckInitializeEmptyDisk -ConfigFileName "$f" -OutputFileName "$auto_gen_config_file"

        Mount-Wsl2Disks -ConfigFileName "$auto_gen_config_file"

        if ($genBashScript) {
            $bashFile  = "$($PSScriptRoot)\.bash_aliases_1"
            Generate-AliasScript -ConfigFileName "$auto_gen_config_file" -aliasFile $bashFile
            $targetFile1 = "\\wsl$\Ubuntu\home\kevin\.bash_aliases_1"
            Sync-FileIfChanged_contentbased -SourcePath $bashFile -TargetPath $targetFile1
        }

        if ($a) {
            wsl -l -v
            #Usbipd\setupUSB_WSL.ps1
        }
        $scriptWinPath = Join-Path $PSScriptRoot "sh-scripts\last_step.sh"
        $scriptLinuxPath = Translate-WinPath2LinuxPath -WinPath $scriptWinPath
        $wslUser = (wsl whoami).Trim()
        & wsl --user root --exec bash $scriptLinuxPath $wslUser
        
        Write-Host "[INFO] Workflow completed successfully." -ForegroundColor Green
    }
}

# --- Script Entry Point Guard ---
# Ensures Main() runs automatically only when executed directly from the terminal
if ($MyInvocation.MyCommand.Path -eq $PSCommandPath) {
    Main @args
    wsl.exe --cd ~
}
