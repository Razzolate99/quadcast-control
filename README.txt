QUADCAST COLOR CONTROL

For HyperX QuadCast 2 S on Windows. No downloads or additional runtime required.

1. Keep all files together. If using the ZIP, extract it first.
2. Close NGENUITY, OpenRGB, or other programs controlling the microphone RGB.
3. Double-click Launch.cmd.
4. Click Detect, choose a color and brightness, then click Apply color.
5. Keep the window open while using the color. Brightness 0 turns the lighting off.

Stop control releases the USB handle and stops updates; it does not restore a
specific color. Closing the window does the same. Reconnect the microphone if
you want it to reload its saved lighting. No onboard settings are saved.

This first version supports one QuadCast 2 S and a solid color across its 108
body LEDs. It does not alter recording levels, audio settings, firmware, or
the separate top indicator. It sends periodic lighting packets while active.
Detection alone sends no lighting commands. GUI construction and packet tests
do not confirm a physical lighting change; that requires clicking Apply.

Validation in the build session: packet self-tests passed and the Windows Forms
window opened and closed successfully. Windows returned access denied (error 5)
when the session tried to open the controller. A physical color change has not
been verified. If Detect reports access denied when you launch it directly,
close competing RGB software and try again; device access policies can also
block the connection.

The interface is PowerShell/Windows Forms. NativeHid.cs is a small Windows API
bridge compiled in memory by PowerShell's built-in Add-Type. You do not need
Visual Studio, a .NET SDK, or a separate C# installation.

Launch.cmd sets ExecutionPolicy Bypass for its child process only; it makes
no persistent execution-policy changes. Managed corporate policies may still
prevent execution. Errors from the HID controller appear in the GUI.

Validation commands (run in Windows PowerShell from this folder):
  .\QuadCast-Control.ps1 -SelfTest
  .\QuadCast-Control.ps1 -CheckOnly

Protocol adapted from OpenRGB HyperXMicrophoneV2Controller:
https://gitlab.com/CalcProgrammer1/OpenRGB/-/tree/master/Controllers/HyperXMicrophoneV2Controller
Original protocol implementation: Morgan Guimard and Logan Phillips.
Distributed under GPL-3.0-or-later; see LICENSE.txt. No affiliation with HyperX.

RESUME.md is the source of truth for resume wording. It lists what the
project does, the stack, the OpenRGB attribution, and claims that are not
verified. Resume tools should follow that file and not infer extra results.
