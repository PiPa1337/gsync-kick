# Registra (o quita con -Uninstall) la tarea programada que corre gsync-kick.ps1 al iniciar sesion.
param([switch]$Uninstall)

$name = 'GSync Kick (AOC)'
if ($Uninstall) {
  Unregister-ScheduledTask -TaskName $name -Confirm:$false
  "Tarea '$name' eliminada."
  return
}

$script = Join-Path $PSScriptRoot 'gsync-kick.ps1'
$act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`""
$trg = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
$set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 1)
Register-ScheduledTask -TaskName $name -Action $act -Trigger $trg -Settings $set -Description 'Re-negocia G-Sync en el monitor con modulo G-Sync al iniciar sesion' -Force | Out-Null
"Tarea '$name' registrada: corre $script al iniciar sesion."
