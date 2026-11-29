# Re-activa G-Sync en el AOC G2460PG al iniciar sesion, despertar de suspension o desbloquear Windows:
# apaga y prende las flags globales de G-Sync del driver (VRRFEATUREINDICATOR, VRRREQUESTSTATE y VRR_MODE)
# para forzar el re-handshake del modulo G-Sync.
param(
  [string]$MonitorId = 'AOC2460',
  [int]$OffMs = 2000,
  [int]$DelaySec = 0,
  [switch]$NoModeKick,
  [switch]$ModeKick,  # obsoleto: el cambio de frecuencia ahora es el default (usar -NoModeKick para omitirlo)
  [string]$Source = 'manual'
)

Add-Type @'
using System; using System.Runtime.InteropServices;
public static class Disp {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Ansi)]
  public struct DISPLAY_DEVICE {
    public int cb;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string DeviceName;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string DeviceString;
    public int StateFlags;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string DeviceID;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string DeviceKey;
  }
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Ansi)]
  public struct DEVMODE {
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmDeviceName;
    public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
    public int dmFields;
    public int dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
    public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmFormName;
    public short dmLogPixels;
    public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
    public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
  }
  [DllImport("user32.dll", CharSet=CharSet.Ansi)] public static extern bool EnumDisplayDevices(string dev, int i, ref DISPLAY_DEVICE dd, int f);
  [DllImport("user32.dll", CharSet=CharSet.Ansi)] public static extern bool EnumDisplaySettings(string dev, int modeNum, ref DEVMODE dm);
  [DllImport("user32.dll", CharSet=CharSet.Ansi)] public static extern int ChangeDisplaySettingsEx(string dev, ref DEVMODE dm, IntPtr hwnd, uint flags, IntPtr lParam);

  public static string KickMode(string devName, int holdMs) {
    DEVMODE cur = new DEVMODE(); cur.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
    if (!EnumDisplaySettings(devName, -1, ref cur)) return "no-cur-mode";
    int origHz = cur.dmDisplayFrequency;
    int altHz = 0;
    DEVMODE m = new DEVMODE(); m.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
    for (int i = 0; EnumDisplaySettings(devName, i, ref m); i++) {
      if (m.dmPelsWidth == cur.dmPelsWidth && m.dmPelsHeight == cur.dmPelsHeight &&
          m.dmBitsPerPel == cur.dmBitsPerPel && m.dmDisplayFrequency < origHz && m.dmDisplayFrequency > altHz) {
        altHz = m.dmDisplayFrequency;
      }
    }
    if (altHz == 0) return "no-alt-hz";
    DEVMODE alt = cur; alt.dmDisplayFrequency = altHz; alt.dmFields = 0x400000; // DM_DISPLAYFREQUENCY
    int r1 = ChangeDisplaySettingsEx(devName, ref alt, IntPtr.Zero, 0, IntPtr.Zero);
    if (r1 != 0) return "alt-err=" + r1;
    try { System.Threading.Thread.Sleep(holdMs); }
    finally {
      DEVMODE back = cur; back.dmDisplayFrequency = origHz; back.dmFields = 0x400000;
      ChangeDisplaySettingsEx(devName, ref back, IntPtr.Zero, 0, IntPtr.Zero);
    }
    return origHz + "->" + altHz + "->" + origHz + "Hz";
  }
}
public static class NvDrs {
  [DllImport("nvapi64.dll", EntryPoint="nvapi_QueryInterface")] static extern IntPtr QI(uint id);
  [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int F0();
  [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int FP(out IntPtr p);
  [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int FH(IntPtr h);
  [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int FHP(IntPtr h, out IntPtr p);
  [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int FGet(IntPtr h, IntPtr prof, uint id, IntPtr setting);
  [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int FSet(IntPtr h, IntPtr prof, IntPtr setting);
  static T D<T>(uint id) { IntPtr p = QI(id); if (p == IntPtr.Zero) throw new Exception("NVAPI fn 0x" + id.ToString("X")); return (T)(object)Marshal.GetDelegateForFunctionPointer(p, typeof(T)); }

  const int SZ = 0x3020;                   // sizeof(NVDRS_SETTING_V1)
  const int OFF_ID = 4 + 4096;             // version + settingName
  const int OFF_TYPE = OFF_ID + 4;
  const int OFF_CUR = OFF_ID + 4*5 + 4100; // currentValue (tras predefinedValue)
  static IntPtr session, profile;
  static void Chk(int r, string w) { if (r != 0) throw new Exception(w + " fallo: " + r); }

  static IntPtr NewSetting() {
    IntPtr s = Marshal.AllocHGlobal(SZ);
    for (int i = 0; i < SZ; i++) Marshal.WriteByte(s, i, 0);
    Marshal.WriteInt32(s, 0, SZ | (1 << 16));
    return s;
  }
  public static void Open() {
    Chk(D<F0>(0x0150E828)(), "Initialize");
    Chk(D<FP>(0x0694D52E)(out session), "CreateSession");
    Chk(D<FH>(0x375DBD6B)(session), "LoadSettings");
    Chk(D<FHP>(0xDA8466A0)(session, out profile), "GetBaseProfile");
  }
  public static bool TryGet(uint id, out uint val) {
    IntPtr s = NewSetting();
    try {
      int r = D<FGet>(0x73BF8338)(session, profile, id, s);
      if (r != 0) { val = 0; return false; }
      val = (uint)Marshal.ReadInt32(s, OFF_CUR);
      return true;
    } finally { Marshal.FreeHGlobal(s); }
  }
  public static void Set(uint id, uint v) {
    IntPtr s = NewSetting();
    try {
      Marshal.WriteInt32(s, OFF_ID, (int)id);
      Marshal.WriteInt32(s, OFF_TYPE, 0);  // NVDRS_DWORD_TYPE
      Marshal.WriteInt32(s, OFF_CUR, (int)v);
      Chk(D<FSet>(0x577DD202)(session, profile, s), "SetSetting(0x" + id.ToString("X") + ")");
    } finally { Marshal.FreeHGlobal(s); }
  }
  public static void Save() {
    Chk(D<FH>(0xFCBC7E14)(session), "SaveSettings");
  }
  public static void Close() { if (session != IntPtr.Zero) { D<FH>(0xDAD9CFF8)(session); session = IntPtr.Zero; } }
}
'@

$log = Join-Path $PSScriptRoot 'gsync-kick.log'
# Guarda solo las ultimas $LogKeep lineas
$LogKeep = 20
function Log($m) {
  $lines = @(Get-Content $log -ErrorAction SilentlyContinue) + "$(Get-Date -Format s) [$Source] $m"
  $lines | Select-Object -Last $LogKeep | Set-Content $log
}

# Mutex para evitar que dos triggers seguidos (ej. suspension + desbloqueo) se pisen
$mutex = New-Object System.Threading.Mutex($false, 'Local\GSyncKick_Lock')
$hasLock = $false
try {
  try { $hasLock = $mutex.WaitOne(0) }
  catch [System.Threading.AbandonedMutexException] { $hasLock = $true }
  if (-not $hasLock) { Log "Otra instancia ya esta corriendo; se omite"; exit 0 }

  function Find-Target {
    for ($i = 0; $i -lt 10; $i++) {
      $a = New-Object Disp+DISPLAY_DEVICE; $a.cb = [Runtime.InteropServices.Marshal]::SizeOf($a)
      # [NullString]::Value: PowerShell convierte $null en "" al pasarlo como string, y la API necesita NULL
      if (-not [Disp]::EnumDisplayDevices([NullString]::Value, $i, [ref]$a, 0)) { break }
      $m = New-Object Disp+DISPLAY_DEVICE; $m.cb = [Runtime.InteropServices.Marshal]::SizeOf($m)
      if ([Disp]::EnumDisplayDevices($a.DeviceName, 0, [ref]$m, 0) -and $m.DeviceID -match $MonitorId) { return $a.DeviceName }
    }
  }

  # Arranca enseguida; si el monitor todavia no aparece, reintenta cada 0,5 s hasta 15 s
  $target = $null
  for ($t = 0; $t -lt 30 -and -not $target; $t++) { $target = Find-Target; if (-not $target) { Start-Sleep -Milliseconds 500 } }
  if (-not $target) { Log "No se encontro el monitor $MonitorId"; exit 1 }

  # Espera opcional tras detectar el monitor (util al iniciar sesion / despertar / desbloquear)
  if ($DelaySec -gt 0) { Start-Sleep -Seconds $DelaySec }

  # Flags globales de G-Sync/VRR en el perfil base de NVIDIA DRS
  $settings = @(
    @{ Name = 'feat'; Id = [uint32]0x1094F157 } # Toggle the VRR global feature (0=off, 1=on)
    @{ Name = 'req';  Id = [uint32]0x1094F1F7 } # VRR requested state (0=off, 1=FS, 2=FS+windowed)
    @{ Name = 'mode'; Id = [uint32]0x1194F158 } # Enable G-SYNC globally (0=off, 1=FS, 2=FS+windowed)
  )

  $active = @()
  $toggledOff = $false
  $restored = $false
  try {
    [NvDrs]::Open()
    foreach ($s in $settings) {
      [uint32]$v = 0
      if ([NvDrs]::TryGet($s.Id, [ref]$v) -and $v -ne 0) {
        $active += @{ Name = $s.Name; Id = $s.Id; Orig = $v }
      }
    }
    if ($active.Count -eq 0) { Log "G-Sync esta desactivado en el panel; no se toca"; exit 0 }

    # Guardar en DRS solo cambia el perfil: el driver no re-negocia G-Sync con el monitor
    # hasta que hay un cambio de modo (lo que hace el panel de NVIDIA al dar "Aplicar").
    # Por eso, despues de cada guardado se fuerza un cambio de modo (salto de frecuencia).
    $mk1 = 'skip'; $mk2 = 'skip'

    # 1. Apaga todas las flags globales juntas, guarda y fuerza un modeset con VRR apagado
    foreach ($s in $active) { [NvDrs]::Set($s.Id, 0) }
    [NvDrs]::Save()
    $toggledOff = $true
    if (-not $NoModeKick) { Start-Sleep -Milliseconds 500; $mk1 = [Disp]::KickMode($target, 500) }

    Start-Sleep -Milliseconds $OffMs

    # 2. Restaura los valores originales, guarda y fuerza otro modeset: aca el modulo hace el handshake
    foreach ($s in $active) { [NvDrs]::Set($s.Id, $s.Orig) }
    [NvDrs]::Save()
    $restored = $true
    if (-not $NoModeKick) { Start-Sleep -Milliseconds 500; $mk2 = [Disp]::KickMode($target, 500) }

    $extra = " | modeset off=$mk1 on=$mk2"

    $summary = ($active | ForEach-Object { "$($_.Name)=$($_.Orig)" }) -join ' '
    Log "$target ($MonitorId): G-Sync [$summary] -> 0 -> restaurado$extra OK"
  } catch {
    Log "Error: $_"
    exit 1
  } finally {
    # Rollback seguro: si se apago G-Sync y algo fallo antes de restaurar, intenta dejarlo como estaba
    if ($toggledOff -and -not $restored) {
      try {
        foreach ($s in $active) { [NvDrs]::Set($s.Id, $s.Orig) }
        [NvDrs]::Save()
        if (-not $NoModeKick) { [void][Disp]::KickMode($target, 500) }
        Log "Rollback: G-Sync restaurado tras interrupcion"
      } catch {}
    }
    [NvDrs]::Close()
  }
} finally {
  if ($hasLock) { $mutex.ReleaseMutex() }
  $mutex.Dispose()
}
