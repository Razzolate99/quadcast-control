# Resume source of truth: QuadCast Control

Use this file when adding the project to Aaron Ward's resume. Do not invent employers, dates, metrics, users, or hardware results that are not written here. This is a personal project, not a job. Put it under Projects. Do not describe it as professional experience, a product launch, or work for HyperX or HP.

## Identity

- Person: Aaron Ward
- GitHub: https://github.com/Razzolate99/quadcast-control
- Visibility: private
- Project name: QuadCast Control
- One-line description: Windows desktop utility that sets HyperX QuadCast 2 S microphone lighting over USB without NGENUITY.
- Started and published: December 2026
- Role: sole author of this application
- License: GPL-3.0-or-later

## What it does

A small Windows window lets the user pick a solid color and a brightness from 0 to 100, then applies that color to the 108 body LEDs on one HyperX QuadCast 2 S. The window must stay open. The app sends the color again once per second, because this tool does not save the color into the microphone. Closing the window or clicking Stop releases the USB connection and leaves the microphone to return to its previously saved lighting.

Detection only checks that the lighting interface is present. It does not send a color. Brightness 0 turns the body lighting off.

## What it does not do

- Does not change recording level, mute, audio settings, or firmware.
- Does not control the separate top indicator light.
- Does not support more than one QuadCast 2 S.
- Does not save a color onto the device.
- Does not require Visual Studio, a .NET SDK, NGENUITY, or OpenRGB at runtime. Windows PowerShell compiles the small C# USB helper in memory.

## Technologies

List both. GitHub marks the repo as C# because of `NativeHid.cs`, but the application the user runs is PowerShell.

- PowerShell
- C#
- Windows Forms
- USB HID
- P/Invoke against hid.dll, setupapi.dll, and kernel32.dll
- Overlapped read and write with a 600 ms timeout
- Windows batch launcher (`Launch.cmd`)

## Technical work that is true

- Finds the QuadCast 2 S lighting interface by USB id `vid_03f0`, `pid_02b5`, interface `mi_01`.
- Checks that the interface uses vendor usage `FF00` on usage page `FF13`, and that the output report is 64 bytes.
- Builds seven 64-byte packets: one header plus six pages that carry the same red, green, and blue for up to 20 LEDs each, 108 LEDs total.
- Scales each color channel by the brightness percentage.
- Writes each packet and checks that the controller's reply echoes the packet's command bytes.
- Reports access errors, timeouts, and unexpected replies instead of continuing. A common cause is NGENUITY or OpenRGB already holding the device.
- Includes a packet self-test for packet count, RGB scaling, the final LED boundary, and brightness 0.

## Attribution

The lighting packet format is adapted from OpenRGB's HyperXMicrophoneV2Controller by Morgan Guimard and Logan Phillips:

https://gitlab.com/CalcProgrammer1/OpenRGB/-/tree/master/Controllers/HyperXMicrophoneV2Controller

Do not say Aaron designed or reverse engineered this USB protocol from scratch. Say he adapted the published OpenRGB protocol into a dependency-free Windows controller. There is no affiliation with HyperX, HP, or OpenRGB.

## Verification

Safe to say:

- Packet self-tests passed.
- The Windows Forms window was opened and closed without sending device commands.

Not verified, so do not claim it:

- A physical color change on a connected microphone was not confirmed. The build session got Windows access denied (error 5) when it tried to open the controller.
- No user count, download count, performance metric, or production deployment exists.

## Safe resume bullets

Use at most two. Do not add numbers that are not in this file.

- Built a Windows desktop utility in PowerShell and C# that sets HyperX QuadCast 2 S lighting over USB HID, including device enumeration, report checks, and a color and brightness window.
- Adapted OpenRGB's published QuadCast lighting packets into a dependency-free controller that updates 108 body LEDs and refreshes the color once per second while the window stays open.

## Skills this can support

Windows systems programming, USB HID, P/Invoke, PowerShell, C#, WinForms, hardware protocol implementation from a published reference, and defensive device error handling.

## Do not claim

- Original USB protocol research or unaided reverse engineering
- Audio, firmware, or driver development
- A confirmed lighting change on physical hardware
- Users, customers, downloads, latency, or other metrics
- Employment, contract work, or an affiliation with HyperX or HP
- That the repository is public
