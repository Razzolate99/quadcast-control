# SPDX-License-Identifier: GPL-3.0-or-later
# QuadCast 2 S direct-lighting protocol adapted from OpenRGB's
# HyperXMicrophoneV2Controller by Morgan Guimard and Logan Phillips.
[CmdletBinding()]
param([switch]$CheckOnly, [switch]$SelfTest, [switch]$GuiTest, [switch]$Minimized)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -Path (Join-Path $PSScriptRoot 'NativeHid.cs')

function Get-ColorPackets([System.Drawing.Color]$Color, [int]$Brightness) {
    $packets = [System.Collections.Generic.List[byte[]]]::new()
    $header = [byte[]]::new(64)
    $header[0] = 0x44; $header[1] = 1; $header[2] = 6
    $packets.Add($header)
    $r = [byte][Math]::Round($Color.R * $Brightness / 100)
    $g = [byte][Math]::Round($Color.G * $Brightness / 100)
    $b = [byte][Math]::Round($Color.B * $Brightness / 100)
    for ($page = 0; $page -lt 6; $page++) {
        $packet = [byte[]]::new(64)
        $packet[0] = 0x44; $packet[1] = 2; $packet[2] = $page
        for ($i = 0; $i -lt 20 -and ($page * 20 + $i) -lt 108; $i++) {
            $packet[4 + 3*$i] = $r; $packet[5 + 3*$i] = $g; $packet[6 + 3*$i] = $b
        }
        $packets.Add($packet)
    }
    return ,$packets
}
if ($SelfTest) {
    $p = Get-ColorPackets ([System.Drawing.Color]::FromArgb(240,100,20)) 50
    if ($p.Count -ne 7 -or $p[0][2] -ne 6 -or $p[1][4] -ne 120 -or $p[1][5] -ne 50 -or $p[1][6] -ne 10 -or $p[6][25] -ne 120 -or $p[6][28] -ne 0) { throw 'Packet test failed' }
    $off = Get-ColorPackets ([System.Drawing.Color]::White) 0
    if ($off[1][4] -ne 0) { throw 'Brightness test failed' }
    Write-Output 'PASS: native helper compiled; packet count, RGB scaling, final LED boundary, and lights-off checks.'
    return
}
if ($CheckOnly) {
    $device = [QuadCastControl.Device]::Open()
    try { Write-Output "Detected QuadCast 2 S RGB interface. Input=$($device.InputLength), Output=$($device.OutputLength). No commands sent." }
    finally { $device.Dispose() }
    return
}

# ---------------------------------------------------------------------------
# Tray application
# ---------------------------------------------------------------------------
Add-Type -Namespace QuadCastControl -Name NativeUi -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool DestroyIcon(IntPtr handle);
[DllImport("shell32.dll")] public static extern int SetCurrentProcessExplicitAppUserModelID([MarshalAs(UnmanagedType.LPWStr)] string appId);
'@

# One instance only. A second launch asks the running copy to show its window.
$script:mutex = $null
$script:showSignal = $null
if (-not $GuiTest) {
    $createdNew = $false
    $script:mutex = [System.Threading.Mutex]::new($true, 'Local\QuadCastColorControl', [ref]$createdNew)
    $script:showSignal = [System.Threading.EventWaitHandle]::new($false, [System.Threading.EventResetMode]::AutoReset, 'Local\QuadCastColorControl.Show')
    if (-not $createdNew) {
        if (-not $Minimized) { [void]$script:showSignal.Set() }
        $script:showSignal.Dispose(); $script:mutex.Dispose()
        return
    }
}

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace QuadCastControl {
 public static class TaskbarIdentity {
  [StructLayout(LayoutKind.Sequential, Pack=4)]
  struct PropertyKey { public Guid FormatId; public uint PropertyId; public PropertyKey(Guid f, uint p) { FormatId=f; PropertyId=p; } }
  [StructLayout(LayoutKind.Explicit, Size=24)]
  struct PropVariant { [FieldOffset(0)] public ushort VarType; [FieldOffset(8)] public IntPtr Pointer; }
  [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IPropertyStore {
   [PreserveSig] int GetCount(out uint count);
   [PreserveSig] int GetAt(uint index, out PropertyKey key);
   [PreserveSig] int GetValue(ref PropertyKey key, out PropVariant value);
   [PreserveSig] int SetValue(ref PropertyKey key, ref PropVariant value);
   [PreserveSig] int Commit();
  }
  [DllImport("shell32.dll")] static extern int SHGetPropertyStoreForWindow(IntPtr hwnd, ref Guid iid, [MarshalAs(UnmanagedType.Interface)] out IPropertyStore store);
  [DllImport("ole32.dll")] static extern int PropVariantClear(ref PropVariant value);
  static readonly Guid Fmt = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3");
  static void SetString(IPropertyStore store, uint id, string text) {
   PropertyKey key = new PropertyKey(Fmt, id);
   PropVariant value = new PropVariant(); value.VarType = 31; value.Pointer = Marshal.StringToCoTaskMemUni(text);
   try { int hr = store.SetValue(ref key, ref value); if (hr != 0) Marshal.ThrowExceptionForHR(hr); }
   finally { PropVariantClear(ref value); }
  }
  // Gives one window its own taskbar group, icon, and pin/relaunch command.
  public static void Apply(IntPtr hwnd, string appId, string iconResource, string relaunchCommand, string displayName) {
   Guid iid = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99");
   IPropertyStore store;
   int hr = SHGetPropertyStoreForWindow(hwnd, ref iid, out store);
   if (hr != 0) Marshal.ThrowExceptionForHR(hr);
   try {
    if (relaunchCommand != null) { SetString(store, 2, relaunchCommand); SetString(store, 4, displayName); }
    if (iconResource != null) SetString(store, 3, iconResource);
    SetString(store, 5, appId);
    store.Commit();
   } finally { Marshal.ReleaseComObject(store); }
  }
 }
}
'@

# Give this process its own taskbar identity so Windows shows our icon
# instead of grouping the window under powershell.exe.
[void][QuadCastControl.NativeUi]::SetCurrentProcessExplicitAppUserModelID('WardenDevelopment.QuadCastColorControl')
[System.Windows.Forms.Application]::EnableVisualStyles()
$script:device = $null
$script:active = $false
$script:failing = $false
$script:retryIn = 0
$script:exiting = $false
$script:hintShown = $false
$script:trayIcon = $null
$script:iconHandle = [IntPtr]::Zero
$script:selectedColor = [System.Drawing.Color]::FromArgb(139,92,246)
$script:startBrightness = 70

# Saved settings (last color, brightness, and whether lighting was on).
$script:settingsPath = Join-Path $env:APPDATA 'QuadCast-Control\settings.json'
$script:saved = $null
if (-not $GuiTest -and (Test-Path $script:settingsPath)) {
    try { $script:saved = Get-Content -Raw $script:settingsPath | ConvertFrom-Json } catch { $script:saved = $null }
}
if ($null -ne $script:saved) {
    try { $script:selectedColor = [System.Drawing.ColorTranslator]::FromHtml([string]$script:saved.Color) } catch { }
    try { $b = [int]$script:saved.Brightness; if ($b -ge 0 -and $b -le 100) { $script:startBrightness = $b } } catch { }
}
$script:appliedColor = $script:selectedColor
$script:appliedBrightness = $script:startBrightness

$script:startupShortcut = Join-Path ([Environment]::GetFolderPath('Startup')) 'QuadCast Color Control.lnk'
$script:launcherPath = Join-Path $PSScriptRoot 'QuadCast-Control.vbs'
$script:iconPath = Join-Path $PSScriptRoot 'QuadCast.ico'
$script:appIcon = $null
$script:windowIcon = $null
if (Test-Path $script:iconPath) {
    # Full-size frame for the window and taskbar button.
    try { $script:windowIcon = [System.Drawing.Icon]::new($script:iconPath) } catch { $script:windowIcon = $null }
    # Ask for the small-icon size so the tray picks the crisp 16/24 px frame instead of shrinking 256 px.
    try { $script:appIcon = [System.Drawing.Icon]::new($script:iconPath, [System.Windows.Forms.SystemInformation]::SmallIconSize) } catch { $script:appIcon = $null }
}

function Format-Hex([System.Drawing.Color]$Color) { '#{0:X2}{1:X2}{2:X2}' -f $Color.R,$Color.G,$Color.B }

$form = [System.Windows.Forms.Form]::new()
$form.Text = 'QuadCast Color Control'
$form.ClientSize = [System.Drawing.Size]::new(520,480)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.Font = [System.Drawing.Font]::new('Segoe UI',10)
$form.BackColor = [System.Drawing.Color]::FromArgb(24,26,33)
$form.ForeColor = [System.Drawing.Color]::FromArgb(235,237,245)
function Add-Label($Text,$X,$Y,$Width,$Height) {
    $l = [System.Windows.Forms.Label]::new(); $l.Text=$Text
    $l.SetBounds($X,$Y,$Width,$Height); $form.Controls.Add($l); return $l
}
function Add-Button($Text,$X,$Y,$Width,$Height) {
    $b=[System.Windows.Forms.Button]::new(); $b.Text=$Text
    $b.SetBounds($X,$Y,$Width,$Height); $b.FlatStyle='Flat'
    $b.BackColor=[System.Drawing.Color]::FromArgb(44,47,60)
    $form.Controls.Add($b); return $b
}
$title=Add-Label 'QUADCAST / COLOR CONTROL' 24 22 475 30
$title.Font=[System.Drawing.Font]::new('Segoe UI',16,[System.Drawing.FontStyle]::Bold)
$subtitle=Add-Label 'HyperX QuadCast 2 S  -  direct USB lighting' 26 60 460 24
$preview=[System.Windows.Forms.Panel]::new(); $preview.SetBounds(26,103,80,70)
$preview.BackColor=$script:selectedColor; $form.Controls.Add($preview)
$hex=Add-Label (Format-Hex $script:selectedColor) 124 108 180 28
$hex.Font=[System.Drawing.Font]::new('Consolas',16)
$pick=Add-Button 'Choose color...' 310 110 180 42

function Select-Color([System.Drawing.Color]$Color) {
    $script:selectedColor=$Color; $preview.BackColor=$Color; $hex.Text=Format-Hex $Color
}
$pick.Add_Click({
    $dialog=[System.Windows.Forms.ColorDialog]::new(); $dialog.FullOpen=$true; $dialog.Color=$script:selectedColor
    if($dialog.ShowDialog($form) -eq 'OK') { Select-Color $dialog.Color }
    $dialog.Dispose()
})
$presets=[ordered]@{ Red='EF4444'; Amber='F59E0B'; Green='22C55E'; Cyan='06B6D4'; Blue='3B82F6'; Purple='8B5CF6'; Pink='EC4899'; White='FFFFFF' }
$i=0
foreach($name in $presets.Keys) {
    $button=Add-Button '' (26+$i*59) 190 51 32
    $button.Tag=[System.Drawing.ColorTranslator]::FromHtml('#'+$presets[$name]); $button.BackColor=$button.Tag
    $button.AccessibleName="$name #$($presets[$name])"
    $button.Add_Click({ param($sender,$eventArgs) Select-Color $sender.Tag })
    $i++
}
$brightnessLabel=Add-Label "Brightness: $($script:startBrightness)%" 26 240 450 24
$brightness=[System.Windows.Forms.TrackBar]::new(); $brightness.SetBounds(20,269,478,42)
$brightness.Minimum=0; $brightness.Maximum=100; $brightness.Value=$script:startBrightness; $brightness.TickFrequency=10
$form.Controls.Add($brightness)
$brightness.Add_ValueChanged({ $brightnessLabel.Text="Brightness: $($brightness.Value)%" })
$apply=Add-Button 'Apply color' 26 321 166 43
$apply.BackColor=[System.Drawing.Color]::FromArgb(104,65,202)
$stop=Add-Button 'Stop control' 204 321 137 43
$detect=Add-Button 'Detect' 353 321 137 43
$status=Add-Label 'Click Detect to check your microphone.' 26 380 466 42
$startupBox=[System.Windows.Forms.CheckBox]::new(); $startupBox.Text='Start with Windows (in the tray)'
$startupBox.SetBounds(26,424,400,26); $startupBox.Checked=(Test-Path $script:startupShortcut)
$form.Controls.Add($startupBox)
$note=Add-Label 'Closing this window keeps the color running in the tray. Right-click the tray icon to exit.' 26 452 474 22
$note.Font=[System.Drawing.Font]::new('Segoe UI',8)

# Tag the window itself so the taskbar button uses our icon, not powershell.exe's.
$form.Add_HandleCreated({
    try {
        $iconRes = if(Test-Path $script:iconPath) { "$($script:iconPath),0" } else { $null }
        $relaunch = '"' + (Join-Path $env:WINDIR 'System32\wscript.exe') + '" "' + $script:launcherPath + '"'
        [QuadCastControl.TaskbarIdentity]::Apply($form.Handle, 'WardenDevelopment.QuadCastColorControl', $iconRes, $relaunch, 'QuadCast Color Control')
    } catch { }
})

$timer=[System.Windows.Forms.Timer]::new(); $timer.Interval=1000
$tray=[System.Windows.Forms.NotifyIcon]::new()

function Get-ActiveText { "Controlling lighting: $(Format-Hex $script:appliedColor), $($script:appliedBrightness)% brightness." }

function Update-TrayIcon {
    $tip = if(-not $script:active) { 'QuadCast - not controlling' }
           elseif($script:failing) { 'QuadCast - waiting for microphone' }
           else { "QuadCast - $(Format-Hex $script:appliedColor) at $($script:appliedBrightness)%" }
    $tray.Text=$tip
    # Use QuadCast.ico from the app folder when it exists; otherwise draw a mic in the active color.
    if($null -ne $script:appIcon) {
        if($tray.Icon -ne $script:appIcon) {
            $tray.Icon=$script:appIcon
            $form.Icon = if($null -ne $script:windowIcon) { $script:windowIcon } else { $script:appIcon }
        }
        return
    }
    $color =if($script:active -and -not $script:failing) { $script:appliedColor } else { [System.Drawing.Color]::FromArgb(130,132,145) }
    $bmp=[System.Drawing.Bitmap]::new(32,32)
    $g=[System.Drawing.Graphics]::FromImage($bmp)
    $brush=[System.Drawing.SolidBrush]::new($color)
    $pen=[System.Drawing.Pen]::new($color,3)
    $outline=[System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(170,0,0,0),1)
    $path=[System.Drawing.Drawing2D.GraphicsPath]::new()
    try {
        $g.SmoothingMode='AntiAlias'; $g.Clear([System.Drawing.Color]::Transparent)
        $path.AddArc(9,1,14,14,180,180); $path.AddArc(9,9,14,14,0,180); $path.CloseFigure()
        $g.FillPath($brush,$path); $g.DrawPath($outline,$path)
        $g.DrawArc($pen,5,7,22,19,0,180)
        $g.DrawLine($pen,16,26,16,30); $g.DrawLine($pen,9,30,23,30)
        $handle=$bmp.GetHicon()
        $icon=[System.Drawing.Icon]::FromHandle($handle)
    } finally { $path.Dispose(); $outline.Dispose(); $pen.Dispose(); $brush.Dispose(); $g.Dispose(); $bmp.Dispose() }
    $oldIcon=$script:trayIcon; $oldHandle=$script:iconHandle
    $tray.Icon=$icon; $form.Icon=$icon
    $script:trayIcon=$icon; $script:iconHandle=$handle
    if($null -ne $oldIcon) { $oldIcon.Dispose(); [void][QuadCastControl.NativeUi]::DestroyIcon($oldHandle) }
}

function Save-Settings {
    if($GuiTest) { return }
    try {
        [void](New-Item -ItemType Directory -Force -Path (Split-Path $script:settingsPath))
        [ordered]@{ Color=(Format-Hex $script:appliedColor); Brightness=$script:appliedBrightness; Active=$script:active } |
            ConvertTo-Json | Set-Content -Path $script:settingsPath -Encoding UTF8
    } catch { }
}

function Set-RunAtStartup([bool]$Enabled) {
    try {
        if($Enabled) {
            $shell=New-Object -ComObject WScript.Shell
            $link=$shell.CreateShortcut($script:startupShortcut)
            $link.TargetPath=Join-Path $env:WINDIR 'System32\wscript.exe'
            $link.Arguments='"' + $script:launcherPath + '" /minimized'
            $link.WorkingDirectory=$PSScriptRoot
            $link.Description='QuadCast Color Control (tray)'
            if(Test-Path $script:iconPath) { $link.IconLocation="$($script:iconPath),0" }
            $link.Save()
        } elseif(Test-Path $script:startupShortcut) {
            Remove-Item -Path $script:startupShortcut -Force
        }
    } catch { $status.Text='Could not change startup setting: ' + $_.Exception.Message }
    $startupBox.Checked=(Test-Path $script:startupShortcut)
}

function Show-Error([string]$Message) {
    $status.Text=$Message
    if(-not $form.Visible) { $tray.ShowBalloonTip(5000,'QuadCast Color Control',$Message,[System.Windows.Forms.ToolTipIcon]::Warning) }
}
function Close-Device {
    if($null -ne $script:device) { try { $script:device.Dispose() } catch { }; $script:device=$null }
}
function Disconnect-Controller {
    $script:active=$false; $script:failing=$false; $timer.Stop(); Close-Device; Update-TrayIcon
}
function Connect-Controller {
    if($null -eq $script:device) { $script:device=[QuadCastControl.Device]::Open() }
}
function Send-SelectedColor {
    $packets=Get-ColorPackets $script:appliedColor $script:appliedBrightness
    $script:device.Flush()
    foreach($packet in $packets) { $script:device.Exchange($packet) }
}
function Start-Lighting {
    $timer.Stop(); $form.UseWaitCursor=$true; $apply.Enabled=$false
    try {
        $script:appliedColor=$script:selectedColor; $script:appliedBrightness=$brightness.Value
        Connect-Controller; Send-SelectedColor
        $script:active=$true; $script:failing=$false; $script:retryIn=0; $timer.Start()
        $status.Text=Get-ActiveText
        Save-Settings; Update-TrayIcon
    } catch { Disconnect-Controller; Show-Error $_.Exception.GetBaseException().Message }
    finally { $form.UseWaitCursor=$false; $apply.Enabled=$true }
}
# Used at launch: resume the saved color, retrying quietly until the mic is ready.
function Resume-Lighting {
    $script:appliedColor=$script:selectedColor; $script:appliedBrightness=$brightness.Value
    $script:active=$true; $script:failing=$false; $script:retryIn=0
    $status.Text='Restoring saved lighting...'
    $timer.Start(); Update-TrayIcon
}
function Stop-Lighting {
    Disconnect-Controller; Save-Settings
    $status.Text='Control stopped. The microphone may return to its saved lighting.'
}
function Show-MainWindow {
    $form.Show()
    if($form.WindowState -eq [System.Windows.Forms.FormWindowState]::Minimized) { $form.WindowState='Normal' }
    $form.Activate(); $form.BringToFront()
}
function Hide-MainWindow {
    $form.Hide()
    if(-not $script:hintShown) {
        $script:hintShown=$true
        $tray.ShowBalloonTip(3000,'QuadCast Color Control','Still running in the tray. Right-click the icon to exit.',[System.Windows.Forms.ToolTipIcon]::Info)
    }
}
function Exit-App {
    $script:exiting=$true
    $timer.Stop(); Close-Device
    $tray.Visible=$false
    $form.Close()
    $script:context.ExitThread()
}

$detect.Add_Click({
    try { Disconnect-Controller; Connect-Controller; $status.Text='QuadCast 2 S detected. Choose a color and click Apply.' }
    catch { Disconnect-Controller; $status.Text=$_.Exception.GetBaseException().Message }
})
$apply.Add_Click({ Start-Lighting })
$stop.Add_Click({ Stop-Lighting })
$startupBox.Add_Click({ Set-RunAtStartup $startupBox.Checked })

$timer.Add_Tick({
    if(-not $script:active) { return }
    if($script:retryIn -gt 0) { $script:retryIn--; return }
    try {
        Connect-Controller; Send-SelectedColor
        if($script:failing -or $status.Text -ne (Get-ActiveText)) {
            $script:failing=$false; $status.Text=Get-ActiveText; Update-TrayIcon
        }
    } catch {
        # Keep trying every 5 seconds (mic unplugged, PC waking up, etc.).
        Close-Device; $script:retryIn=4
        if(-not $script:failing) {
            $script:failing=$true
            $status.Text='Waiting for microphone (retrying): ' + $_.Exception.GetBaseException().Message
            Update-TrayIcon
        }
    }
})

# Window: closing or minimizing hides to the tray instead of quitting.
$form.Add_FormClosing({ param($sender,$e)
    if(-not $script:exiting -and $e.CloseReason -eq [System.Windows.Forms.CloseReason]::UserClosing) {
        $e.Cancel=$true; Hide-MainWindow
    }
})
$form.Add_Resize({ if($form.WindowState -eq [System.Windows.Forms.FormWindowState]::Minimized) { Hide-MainWindow } })

# Tray menu
$menu=[System.Windows.Forms.ContextMenuStrip]::new()
$miOpen=[System.Windows.Forms.ToolStripMenuItem]::new('Open QuadCast Control')
$miOpen.Font=[System.Drawing.Font]::new($miOpen.Font,[System.Drawing.FontStyle]::Bold)
$miOpen.Add_Click({ Show-MainWindow })
$miColors=[System.Windows.Forms.ToolStripMenuItem]::new('Quick color')
foreach($name in $presets.Keys) {
    $c=[System.Drawing.ColorTranslator]::FromHtml('#'+$presets[$name])
    $swatch=[System.Drawing.Bitmap]::new(16,16)
    $sg=[System.Drawing.Graphics]::FromImage($swatch); $sg.Clear($c); $sg.DrawRectangle([System.Drawing.Pens]::Gray,0,0,15,15); $sg.Dispose()
    $item=[System.Windows.Forms.ToolStripMenuItem]::new($name,$swatch)
    $item.Tag=$c
    $item.Add_Click({ param($sender,$eventArgs) Select-Color $sender.Tag; Start-Lighting })
    [void]$miColors.DropDownItems.Add($item)
}
$miResume=[System.Windows.Forms.ToolStripMenuItem]::new('Apply selected color')
$miResume.Add_Click({ Start-Lighting })
$miStop=[System.Windows.Forms.ToolStripMenuItem]::new('Stop control')
$miStop.Add_Click({ Stop-Lighting })
$miStartup=[System.Windows.Forms.ToolStripMenuItem]::new('Start with Windows')
$miStartup.Add_Click({ Set-RunAtStartup (-not (Test-Path $script:startupShortcut)) })
$miExit=[System.Windows.Forms.ToolStripMenuItem]::new('Exit')
$miExit.Add_Click({ Exit-App })
[void]$menu.Items.Add($miOpen)
[void]$menu.Items.Add([System.Windows.Forms.ToolStripSeparator]::new())
[void]$menu.Items.Add($miColors)
[void]$menu.Items.Add($miResume)
[void]$menu.Items.Add($miStop)
[void]$menu.Items.Add([System.Windows.Forms.ToolStripSeparator]::new())
[void]$menu.Items.Add($miStartup)
[void]$menu.Items.Add($miExit)
$menu.Add_Opening({
    $miStop.Enabled=$script:active
    $miStartup.Checked=(Test-Path $script:startupShortcut)
})
$tray.ContextMenuStrip=$menu
$tray.Add_MouseClick({ param($sender,$e) if($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Show-MainWindow } })

# A second launch of the app brings this window forward.
$signalTimer=[System.Windows.Forms.Timer]::new(); $signalTimer.Interval=500
$signalTimer.Add_Tick({ if($null -ne $script:showSignal -and $script:showSignal.WaitOne(0)) { Show-MainWindow } })

$script:context=[System.Windows.Forms.ApplicationContext]::new()
try {
    Update-TrayIcon
    $tray.Visible=$true
    if($null -ne $script:showSignal) { $signalTimer.Start() }
    if($null -ne $script:saved -and $script:saved.Active) { Resume-Lighting }
    if($GuiTest) {
        $testTimer=[System.Windows.Forms.Timer]::new(); $testTimer.Interval=300
        $testTimer.Add_Tick({ $testTimer.Stop(); Exit-App })
        $form.Add_Shown({ $testTimer.Start() })
    }
    if(-not $Minimized) { Show-MainWindow }
    [System.Windows.Forms.Application]::Run($script:context)
} finally {
    $timer.Stop(); $signalTimer.Stop(); Close-Device
    $tray.Visible=$false; $tray.Dispose()
    $timer.Dispose(); $signalTimer.Dispose(); $menu.Dispose(); $form.Dispose()
    if($null -ne $script:trayIcon) { $script:trayIcon.Dispose(); [void][QuadCastControl.NativeUi]::DestroyIcon($script:iconHandle) }
    if($null -ne $script:appIcon) { $script:appIcon.Dispose() }
    if($null -ne $script:windowIcon) { $script:windowIcon.Dispose() }
    if($null -ne $script:showSignal) { $script:showSignal.Dispose() }
    if($null -ne $script:mutex) { try { $script:mutex.ReleaseMutex() } catch { }; $script:mutex.Dispose() }
}
if($GuiTest) { $testTimer.Dispose(); Write-Output 'PASS: tray app opened and exited without sending device commands.' }
