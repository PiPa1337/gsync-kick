# GSync Kick

Script de PowerShell que arregla un bug de los monitores con **módulo G-Sync original** (G-Sync "Ultimate"/hardware, pre-2019) en Windows: después de reiniciar, el panel de control de NVIDIA dice que G-Sync está activado, pero el monitor no lo está usando. La única solución manual es apagar y prender G-Sync en el panel. Este script lo hace solo al iniciar sesión.

Probado con un **AOC G2460PG** (módulo G-Sync) + un **HP OMEN 24** (G-Sync Compatible), ambos por DisplayPort, en una RTX 3070 con Windows 10.

## Por qué pasa

El módulo G-Sync negocia el modo VRR con la GPU cuando se entrena el enlace DisplayPort. Si el monitor termina de despertar después de que el driver lo enumeró, el driver queda creyendo que G-Sync está activo pero el módulo nunca entró en ese modo. Es más común cuando se mezclan un monitor con módulo y uno G-Sync Compatible.

Cambiar la frecuencia de refresco (144 → 120 → 144 Hz) **no** lo arregla: el driver hace el cambio de modo, pero no renegocia G-Sync porque cree que ya está activo.

## Qué hace

1. Espera a que Windows detecte el monitor (por defecto `AOC2460`, hasta 15 s).
2. Lee por NVAPI el ajuste global de G-Sync del driver (`VRR_MODE`, `0x1194F158`, en el perfil base de DRS). Es el mismo ajuste que cambia el panel de NVIDIA.
3. Si G-Sync está habilitado, lo pone en `0` (off), espera 2 s y lo restaura al valor original. Eso fuerza al driver a renegociar G-Sync con el módulo.
4. Deja una línea en `gsync-kick.log`, junto al script (solo conserva las últimas 5).

Si G-Sync está apagado a propósito en el panel, no toca nada.

## Instalación

1. Cloná o descargá este repo en una carpeta fija (no en `AppData`).
2. Si tu monitor no es el AOC G2460PG, cambiá `$MonitorId` en `gsync-kick.ps1` por el código de tu monitor (por ejemplo, con `Get-CimInstance -Namespace root\wmi WmiMonitorID`).
3. Registrá la tarea programada:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

Para quitarla:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Uninstall
```

Para probarlo a mano mientras el bug está activo:

```powershell
powershell -ExecutionPolicy Bypass -File .\gsync-kick.ps1
```

## Log

`gsync-kick.log` guarda las últimas 5 ejecuciones (las más viejas se borran solas):

```
2026-10-23T22:37:23 \\.\DISPLAY1 (AOC2460): G-Sync 2 -> 0 -> 2 OK
```

Si después de un reinicio G-Sync sigue sin activarse y el log dice `OK`, probablemente el script actuó antes de que el monitor estuviera listo: agregá una espera antes del bloque de NVAPI.

## Parpadeo en juegos

Es otro problema, que este script no toca. Lo que más ayuda:

- Apagar **Hardware-accelerated GPU scheduling** (Settings → System → Display → Graphics settings) y reiniciar.
- Activar G-Sync solo en el monitor con módulo.
- V-Sync activado en el panel de NVIDIA y límite de FPS unos 3 por debajo del máximo (141 en un monitor de 144 Hz).
- ULMB apagado en el menú del monitor.
