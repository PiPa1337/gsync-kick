# Registra (o quita con -Uninstall) la tarea programada que corre gsync-kick.ps1
# al iniciar sesion y al reanudar desde suspension.
param(
  [switch]$Uninstall,
  [int]$DelaySec = 5
)

$name = 'GSync Kick (AOC)'
if ($Uninstall) {
  Unregister-ScheduledTask -TaskName $name -Confirm:$false
  "Tarea '$name' eliminada."
  return
}

$script = Join-Path $PSScriptRoot 'gsync-kick.ps1'
$act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`" -DelaySec $DelaySec"

$logonTrg = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"

# Trigger adicional: al reanudar Windows desde suspension (Power-Troubleshooter Event ID 1)
$eventClass = Get-CimClass -ClassName MSFT_TaskEventTrigger -Namespace Root/Microsoft/Windows/TaskScheduler
$wakeTrg = New-CimInstance -CimClass $eventClass -ClientOnly
$wakeTrg.Subscription = "<QueryList><Query Id='0' Path='System'><Select Path='System'>*[System[Provider[@Name='Microsoft-Windows-Power-Troubleshooter'] and EventID=1]]</Select></Query></QueryList>"
$wakeTrg.Enabled = $true

$set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 1)
Register-ScheduledTask -TaskName $name -Action $act -Trigger @($logonTrg, $wakeTrg) -Settings $set -Description 'Re-negocia G-Sync en el monitor con modulo G-Sync al iniciar sesion y al despertar de suspension' -Force | Out-Null
"Tarea '$name' registrada: corre $script (-DelaySec $DelaySec) al iniciar sesion y al despertar de suspension."
