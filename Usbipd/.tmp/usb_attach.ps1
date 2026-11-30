$busID="1-11"

Write-Host "[INFO] Attempting to unbind and rebind USB device on bus $busID..." -ForegroundColor Yellow
usbipd.exe unbind --busid $busID 2>$null
# 1. Inspect current disks (disk numbers may have shifted)
Get-Disk | Select-Object Number, FriendlyName, BusType, OperationalStatus, PartitionStyle | Format-Table -AutoSize

# 2. Cleanly unbind and re-bind bus $busID
usbipd.exe unbind --busid $busID 2>$null
usbipd.exe bind --busid $busID --force

# 3. Ensure WSL2 is running, then attach
wsl.exe -d Ubuntu --exec true
usbipd.exe attach --wsl --busid $busID
usbipd.exe list
