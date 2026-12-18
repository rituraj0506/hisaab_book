# Registers a Windows task "AK Finance backup": every day at 23:30, and as soon as the laptop is
# on if that time was missed. Run once in PowerShell from the backend folder:
#   powershell -ExecutionPolicy Bypass -File scripts\schedule_backup_windows.ps1
# Optional: -BackupDir "G:\My Drive\AKFinance_backups" to keep the copies in Google Drive.
param(
  [string]$BackupDir = (Join-Path (Resolve-Path "$PSScriptRoot\..\..\..\..") 'AKFinance_backups'),
  [string]$At = '23:30'
)
$backend = (Resolve-Path "$PSScriptRoot\..").Path
New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
$log = Join-Path $BackupDir 'backup.log'
$node = (Get-Command node).Source
$cmd = "set ""BACKUP_DIR=$BackupDir"" && ""$node"" scripts\backup.js >> ""$log"" 2>&1"
$action = New-ScheduledTaskAction -Execute 'cmd.exe' -Argument "/c $cmd" -WorkingDirectory $backend
$trigger = New-ScheduledTaskTrigger -Daily -At $At
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -DontStopIfGoingOnBatteries -AllowStartIfOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 30)
Register-ScheduledTask -TaskName 'AK Finance backup' -Action $action -Trigger $trigger -Settings $settings -Description 'Daily database backup (backend/BACKUP.md)' -Force | Out-Null
Write-Host "Scheduled: every day at $At (or when the laptop is next on). Backups: $BackupDir  Log: $log"
Write-Host "Run it now once: Start-ScheduledTask -TaskName 'AK Finance backup'"
