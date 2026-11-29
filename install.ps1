# Registra (o quita con -Uninstall) la tarea programada que corre gsync-kick.ps1
# al iniciar sesion, al reanudar desde suspension y al desbloquear Windows,
# registra el vigilante que lo corre cuando la pantalla se vuelve a prender,
# y crea un acceso directo en el Menu Inicio con atajo Ctrl+Alt+G.
param(
  [switch]$Uninstall,
  [int]$DelaySec = 5,
  [switch]$NoModeKick,
  [switch]$NoShortcut
)

$name = 'GSync Kick (AOC)'
$watchName = 'GSync Kick Watch (AOC)'
$shortcutPath = Join-Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs" 'GSync Kick.lnk'

if ($Uninstall) {
  Unregister-ScheduledTask -TaskName $name -Confirm:$false -ErrorAction SilentlyContinue
  Stop-ScheduledTask -TaskName $watchName -ErrorAction SilentlyContinue
  Unregister-ScheduledTask -TaskName $watchName -Confirm:$false -ErrorAction SilentlyContinue
  if (Test-Path $shortcutPath) { Remove-Item $shortcutPath -Force }
  "Tareas '$name' y '$watchName' y acceso directo eliminados."
  return
}

$script = Join-Path $PSScriptRoot 'gsync-kick.ps1'
$mkArg = if ($NoModeKick) { ' -NoModeKick' } else { '' }
$userId = "$env:USERDOMAIN\$env:USERNAME"

$act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`" -DelaySec $DelaySec -Source tarea$mkArg"

# 1. Al iniciar sesion
$logonTrg = New-ScheduledTaskTrigger -AtLogOn -User $userId

# 2. Al reanudar desde suspension (Power-Troubleshooter Event ID 1)
$eventClass = Get-CimClass -ClassName MSFT_TaskEventTrigger -Namespace Root/Microsoft/Windows/TaskScheduler
$wakeTrg = New-CimInstance -CimClass $eventClass -ClientOnly
$wakeTrg.Subscription = "<QueryList><Query Id='0' Path='System'><Select Path='System'>*[System[Provider[@Name='Microsoft-Windows-Power-Troubleshooter'] and EventID=1]]</Select></Query></QueryList>"
$wakeTrg.Enabled = $true

# 3. Al desbloquear la sesion (StateChange = 8 -> TASK_SESSION_UNLOCK)
$stateClass = Get-CimClass -ClassName MSFT_TaskSessionStateChangeTrigger -Namespace Root/Microsoft/Windows/TaskScheduler
$unlockTrg = New-CimInstance -CimClass $stateClass -ClientOnly
$unlockTrg.StateChange = 8
$unlockTrg.UserId = $userId
$unlockTrg.Enabled = $true

$set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 1)
Register-ScheduledTask -TaskName $name -Action $act -Trigger @($logonTrg, $wakeTrg, $unlockTrg) -Settings $set -Description 'Re-negocia G-Sync en el monitor con modulo G-Sync al iniciar sesion, despertar de suspension o desbloquear Windows' -Force | Out-Null

# 4. Vigilante: corre siempre en la sesion y lanza el script cuando la pantalla se vuelve a prender
$watch = Join-Path $PSScriptRoot 'gsync-watch.ps1'
$noMk = if ($NoModeKick) { ' -NoModeKick' } else { '' }
$watchAct = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$watch`" -DelaySec $DelaySec$noMk"
$watchSet = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
Stop-ScheduledTask -TaskName $watchName -ErrorAction SilentlyContinue
Register-ScheduledTask -TaskName $watchName -Action $watchAct -Trigger (New-ScheduledTaskTrigger -AtLogOn -User $userId) -Settings $watchSet -Description 'Corre GSync Kick cuando la pantalla se vuelve a prender' -Force | Out-Null
Start-ScheduledTask -TaskName $watchName

if (-not $NoShortcut) {
  $wsh = New-Object -ComObject WScript.Shell
  $lnk = $wsh.CreateShortcut($shortcutPath)
  $lnk.TargetPath = 'powershell.exe'
  $lnk.Arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`"$mkArg"
  $lnk.WorkingDirectory = $PSScriptRoot
  $lnk.WindowStyle = 7
  $lnk.Hotkey = 'CTRL+ALT+G'
  $lnk.Description = 'Re-negocia G-Sync manualmente (GSync Kick)'
  $lnk.Save()
}

"Tareas '$name' (Logon + Wake + Unlock) y '$watchName' (pantalla prendida) registradas, -DelaySec $DelaySec$mkArg" + $(if (-not $NoShortcut) { " y acceso directo creado en Menu Inicio (Ctrl+Alt+G)." } else { '.' })
