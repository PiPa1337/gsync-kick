# GSync Kick

Script de PowerShell que arregla un bug de los monitores con **módulo G-Sync original** (G-Sync "Ultimate"/hardware, pre-2019) en Windows: después de reiniciar, volver de suspensión o desbloquear la sesión tras standby de pantalla, el panel de control de NVIDIA dice que G-Sync está activado, pero el monitor no lo está usando. La única solución manual es apagar y prender G-Sync en el panel. Este script lo hace solo.

Probado con un **AOC G2460PG** (módulo G-Sync) + un **HP OMEN 24** (G-Sync Compatible), ambos por DisplayPort, en una RTX 3070 con Windows 10.

## Por qué pasa

El módulo G-Sync negocia el modo VRR con la GPU cuando se entrena el enlace DisplayPort. Si el monitor termina de despertar después de que el driver lo enumeró, el driver queda creyendo que G-Sync está activo pero el módulo nunca entró en ese modo. Es más común cuando se mezclan un monitor con módulo y uno G-Sync Compatible.

Cambiar solo la frecuencia de refresco (144 → 120 → 144 Hz) **no** lo arregla: el driver hace el cambio de modo, pero no renegocia G-Sync porque cree que ya está activo.

## Qué hace

1. Toma un **Mutex** (`Local\GSyncKick_Lock`) para evitar que dos triggers seguidos (por ejemplo, despertar + desbloquear sesión) se pisen.
2. Espera a que Windows detecte el monitor (por defecto `AOC2460`, hasta 15 s) y aplica una espera opcional (`-DelaySec`, por defecto `5` s en la tarea programada) para que se estabilice el enlace DisplayPort.
3. Lee por NVAPI las tres flags globales de G-Sync del perfil base de DRS:
   - `0x1094F157` (*Toggle the VRR global feature*)
   - `0x1094F1F7` (*VRR requested state*)
   - `0x1194F158` (*Enable G-SYNC globally*)
4. Si G-Sync está habilitado, apaga todas las flags juntas (`0`), guarda, espera `2 s` y las restaura a sus valores originales en un solo guardado (con **rollback seguro** en `finally` para nunca dejar G-Sync apagado si se interrumpe).
5. Después de **cada** guardado (apagar y reactivar) hace un cambio breve de frecuencia (ej. `144 → 120 → 144 Hz`). Guardar las flags solo cambia el perfil; el driver no re-negocia G-Sync con el monitor hasta que hay un cambio de modo, que es lo que hace el panel de NVIDIA al dar "Aplicar". Se puede omitir con `-NoModeKick`.
6. Deja una línea en `gsync-kick.log`, junto al script, indicando qué lo disparó (`tarea`, `pantalla` o `manual`). Conserva las últimas 20.

Además, `gsync-watch.ps1` queda corriendo oculto en la sesión y ejecuta el script cada vez que la **pantalla se vuelve a prender** tras apagarse por inactividad (sin suspender ni bloquear), un caso que la tarea programada no detecta.

Si G-Sync está apagado a propósito en el panel, no toca nada.

## Instalación

1. Cloná o descargá este repo en una carpeta fija (no en `AppData`).
2. Si tu monitor no es el AOC G2460PG, cambiá `$MonitorId` en `gsync-kick.ps1` por el código de tu monitor (por ejemplo, con `Get-CimInstance -Namespace root\wmi WmiMonitorID`).
3. Registrá la tarea programada (se dispara al **iniciar sesión**, al **despertar de suspensión** y al **desbloquear Windows**) y crea un acceso directo en el Menú Inicio con el atajo **`Ctrl+Alt+G`**. También registra la tarea `GSync Kick Watch (AOC)`, que arranca el vigilante de pantalla al iniciar sesión:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

Opciones de `install.ps1`:
- `-DelaySec 10`: cambia la espera inicial tras detectar el monitor (default `5`).
- `-NoModeKick`: omite los cambios de frecuencia (solo cambia las flags; en general no alcanza).
- `-NoShortcut`: omite el acceso directo del Menú Inicio.
- `-Uninstall`: elimina las tareas programadas y el acceso directo.

Para probarlo a mano (sin espera inicial):

```powershell
powershell -ExecutionPolicy Bypass -File .\gsync-kick.ps1
# o sin los cambios de frecuencia:
powershell -ExecutionPolicy Bypass -File .\gsync-kick.ps1 -NoModeKick
```

## Log

`gsync-kick.log` guarda las últimas 20 ejecuciones (las más viejas se borran solas):

```
2026-12-02T17:00:00 [manual] \\.\DISPLAY1 (AOC2460): G-Sync [feat=1 req=2 mode=2] -> 0 -> restaurado | modeset off=144->120->144Hz on=144->120->144Hz OK
```

## Parpadeo en juegos

Es otro problema, que este script no toca. Lo que más ayuda:

- Apagar **Hardware-accelerated GPU scheduling** (Settings → System → Display → Graphics settings) y reiniciar.
- Activar G-Sync solo en el monitor con módulo.
- V-Sync activado en el panel de NVIDIA y límite de FPS unos 3 por debajo del máximo (141 en un monitor de 144 Hz).
- ULMB apagado en el menú del monitor.
