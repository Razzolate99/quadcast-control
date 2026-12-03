# SPDX-License-Identifier: GPL-3.0-or-later
# QuadCast 2 S direct-lighting protocol adapted from OpenRGB's
# HyperXMicrophoneV2Controller by Morgan Guimard and Logan Phillips.
[CmdletBinding()]
param([switch]$CheckOnly, [switch]$SelfTest, [switch]$GuiTest)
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
[System.Windows.Forms.Application]::EnableVisualStyles()
$script:device = $null
$script:active = $false
$script:selectedColor = [System.Drawing.Color]::FromArgb(139,92,246)
$script:appliedColor = $script:selectedColor
$script:appliedBrightness = 70
$form = [System.Windows.Forms.Form]::new()
$form.Text = 'QuadCast Color Control'
$form.ClientSize = [System.Drawing.Size]::new(520,460)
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
$hex=Add-Label '#8B5CF6' 124 108 180 28
$hex.Font=[System.Drawing.Font]::new('Consolas',16)
$pick=Add-Button 'Choose color...' 310 110 180 42
$pick.Add_Click({
    $dialog=[System.Windows.Forms.ColorDialog]::new(); $dialog.FullOpen=$true; $dialog.Color=$script:selectedColor
    if($dialog.ShowDialog($form) -eq 'OK') {
        $script:selectedColor=$dialog.Color; $preview.BackColor=$dialog.Color
        $hex.Text='#{0:X2}{1:X2}{2:X2}' -f $dialog.Color.R,$dialog.Color.G,$dialog.Color.B
    }
    $dialog.Dispose()
})
$colors=@('EF4444','F59E0B','22C55E','06B6D4','3B82F6','8B5CF6','EC4899','FFFFFF')
for($i=0;$i -lt $colors.Count;$i++) {
    $button=Add-Button '' (26+$i*59) 190 51 32
    $button.Tag=[System.Drawing.ColorTranslator]::FromHtml('#'+$colors[$i]); $button.BackColor=$button.Tag
    $button.AccessibleName='Color #'+$colors[$i]
    $button.Add_Click({ param($sender,$eventArgs)
        $script:selectedColor=$sender.Tag; $preview.BackColor=$sender.Tag
        $hex.Text='#{0:X2}{1:X2}{2:X2}' -f $sender.Tag.R,$sender.Tag.G,$sender.Tag.B
    })
}
$brightnessLabel=Add-Label 'Brightness: 70%' 26 240 450 24
$brightness=[System.Windows.Forms.TrackBar]::new(); $brightness.SetBounds(20,269,478,42)
$brightness.Minimum=0; $brightness.Maximum=100; $brightness.Value=70; $brightness.TickFrequency=10
$form.Controls.Add($brightness)
$brightness.Add_ValueChanged({ $brightnessLabel.Text="Brightness: $($brightness.Value)%" })
$apply=Add-Button 'Apply color' 26 321 166 43
$apply.BackColor=[System.Drawing.Color]::FromArgb(104,65,202)
$stop=Add-Button 'Stop control' 204 321 137 43
$detect=Add-Button 'Detect' 353 321 137 43
$status=Add-Label 'Click Detect to check your microphone.' 26 380 466 42
$note=Add-Label 'Keep this window open to hold the color. Close other RGB controllers.' 26 430 474 24
$note.Font=[System.Drawing.Font]::new('Segoe UI',8)
$timer=[System.Windows.Forms.Timer]::new(); $timer.Interval=1000
function Disconnect-Controller {
    $script:active=$false; $timer.Stop()
    if($null -ne $script:device) { $script:device.Dispose(); $script:device=$null }
}
function Connect-Controller {
    if($null -eq $script:device) { $script:device=[QuadCastControl.Device]::Open() }
}
function Send-SelectedColor {
    $packets=Get-ColorPackets $script:appliedColor $script:appliedBrightness
    $script:device.Flush()
    foreach($packet in $packets) { $script:device.Exchange($packet) }
}
$detect.Add_Click({
    try { Disconnect-Controller; Connect-Controller; $status.Text='QuadCast 2 S detected. Choose a color and click Apply.' }
    catch { Disconnect-Controller; $status.Text=$_.Exception.GetBaseException().Message }
})
$apply.Add_Click({
    $timer.Stop(); $form.UseWaitCursor=$true; $apply.Enabled=$false
    try {
        $script:appliedColor=$script:selectedColor; $script:appliedBrightness=$brightness.Value
        Connect-Controller; Send-SelectedColor; $script:active=$true; $timer.Start()
        $status.Text="Controlling lighting: $($hex.Text), $($brightness.Value)% brightness."
    } catch { Disconnect-Controller; $status.Text=$_.Exception.GetBaseException().Message }
    finally { $form.UseWaitCursor=$false; $apply.Enabled=$true }
})
$stop.Add_Click({ Disconnect-Controller; $status.Text='Control stopped. The microphone may return to its saved lighting.' })
$timer.Add_Tick({
    if($script:active) {
        try { Send-SelectedColor }
        catch { Disconnect-Controller; $status.Text=$_.Exception.GetBaseException().Message }
    }
})
$form.Add_FormClosed({ Disconnect-Controller; $timer.Dispose() })
if($GuiTest) {
    $testTimer=[System.Windows.Forms.Timer]::new(); $testTimer.Interval=300
    $testTimer.Add_Tick({ $testTimer.Stop(); $form.Close() })
    $form.Add_Shown({ $testTimer.Start() })
}
try { [void]$form.ShowDialog() } finally { Disconnect-Controller; $form.Dispose() }
if($GuiTest) { $testTimer.Dispose(); Write-Output 'PASS: Windows Forms GUI opened and closed without sending device commands.' }
