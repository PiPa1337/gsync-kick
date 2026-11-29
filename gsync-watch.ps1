# Queda corriendo en segundo plano y ejecuta gsync-kick.ps1 cada vez que la pantalla
# se vuelve a prender (despues del apagado de pantalla por inactividad, sin suspender ni bloquear).
param(
  [int]$DelaySec = 5,
  [switch]$NoModeKick
)

# Una sola instancia del vigilante por sesion
$mutex = New-Object System.Threading.Mutex($false, 'Local\GSyncKick_Watch')
try { if (-not $mutex.WaitOne(0)) { exit 0 } } catch [System.Threading.AbandonedMutexException] {}

Add-Type -ReferencedAssemblies System.Windows.Forms @'
using System; using System.Diagnostics; using System.Runtime.InteropServices; using System.Windows.Forms;
public class DisplayWatch : NativeWindow {
  [DllImport("user32.dll")] static extern IntPtr RegisterPowerSettingNotification(IntPtr h, ref Guid g, int flags);
  static Guid GUID_CONSOLE_DISPLAY_STATE = new Guid("6FE69556-704A-47A0-8F24-C28D936FDA47");
  const int WM_POWERBROADCAST = 0x218, PBT_POWERSETTINGCHANGE = 0x8013;
  int last = -1;            // 0 = apagada, 1 = prendida, 2 = atenuada
  DateTime lastRun = DateTime.MinValue;
  string exe, args;

  DisplayWatch(string exe, string args) {
    this.exe = exe; this.args = args;
    CreateHandle(new CreateParams());   // ventana invisible de nivel superior
    RegisterPowerSettingNotification(Handle, ref GUID_CONSOLE_DISPLAY_STATE, 0);
  }
  protected override void WndProc(ref Message m) {
    if (m.Msg == WM_POWERBROADCAST && m.WParam.ToInt32() == PBT_POWERSETTINGCHANGE) {
      // POWERBROADCAST_SETTING: Guid (16 bytes) + DataLength (4) + Data
      int state = Marshal.ReadInt32(m.LParam, 20);
      if (state == 1 && last == 0 && (DateTime.Now - lastRun).TotalSeconds > 20) {
        lastRun = DateTime.Now;
        ProcessStartInfo psi = new ProcessStartInfo(exe, args);
        psi.UseShellExecute = false; psi.CreateNoWindow = true;
        try { Process.Start(psi); } catch {}
      }
      if (state != 2) last = state;   // atenuada no cuenta como apagada ni prendida
    }
    base.WndProc(ref m);
  }
  public static void Run(string exe, string args) {
    DisplayWatch w = new DisplayWatch(exe, args);
    Application.Run();
  }
}
'@

$kick = Join-Path $PSScriptRoot 'gsync-kick.ps1'
$mk = if ($NoModeKick) { ' -NoModeKick' } else { '' }
$kickArgs = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$kick`" -DelaySec $DelaySec -Source pantalla$mk"
[DisplayWatch]::Run('powershell.exe', $kickArgs)
