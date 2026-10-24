# Re-activa G-Sync en el AOC G2460PG al iniciar sesion: apaga y prende el ajuste global de G-Sync
# del driver (VRR_MODE, el mismo que cambia el panel de NVIDIA) para forzar el handshake del modulo.
param([string]$MonitorId = 'AOC2460', [int]$OffMs = 2000)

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
  [DllImport("user32.dll", CharSet=CharSet.Ansi)] public static extern bool EnumDisplayDevices(string dev, int i, ref DISPLAY_DEVICE dd, int f);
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
  public static uint Get(uint id) {
    IntPtr s = NewSetting();
    try { Chk(D<FGet>(0x73BF8338)(session, profile, id, s), "GetSetting"); return (uint)Marshal.ReadInt32(s, OFF_CUR); }
    finally { Marshal.FreeHGlobal(s); }
  }
  public static void Set(uint id, uint v) {
    IntPtr s = NewSetting();
    try {
      Marshal.WriteInt32(s, OFF_ID, (int)id);
      Marshal.WriteInt32(s, OFF_TYPE, 0);  // NVDRS_DWORD_TYPE
      Marshal.WriteInt32(s, OFF_CUR, (int)v);
      Chk(D<FSet>(0x577DD202)(session, profile, s), "SetSetting");
      Chk(D<FH>(0xFCBC7E14)(session), "SaveSettings");
    } finally { Marshal.FreeHGlobal(s); }
  }
  public static void Close() { if (session != IntPtr.Zero) D<FH>(0xDAD9CFF8)(session); }
}
'@

$log = Join-Path $PSScriptRoot 'gsync-kick.log'
# Guarda solo las ultimas $LogKeep lineas
$LogKeep = 5
function Log($m) {
  $lines = @(Get-Content $log -ErrorAction SilentlyContinue) + "$(Get-Date -Format s) $m"
  $lines | Select-Object -Last $LogKeep | Set-Content $log
}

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

$VRR_MODE = 0x1194F158   # 0 = off, 1 = pantalla completa, 2 = pantalla completa y ventana
try {
  [NvDrs]::Open()
  $orig = [NvDrs]::Get($VRR_MODE)
  if ($orig -eq 0) { Log "G-Sync esta desactivado en el panel; no se toca"; exit 0 }
  [NvDrs]::Set($VRR_MODE, 0); Start-Sleep -Milliseconds $OffMs
  [NvDrs]::Set($VRR_MODE, $orig)
  Log "$target ($MonitorId): G-Sync $orig -> 0 -> $orig OK"
} catch { Log "Error: $_"; exit 1 }
finally { [NvDrs]::Close() }
