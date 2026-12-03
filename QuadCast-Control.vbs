' Starts QuadCast Color Control with no console window or terminal tab.
' Double-click to open. "/minimized" starts it straight into the tray.
Option Explicit
Dim fso, shell, folder, extra
Set fso = CreateObject("Scripting.FileSystemObject")
Set shell = CreateObject("WScript.Shell")
folder = fso.GetParentFolderName(WScript.ScriptFullName)
extra = ""
If WScript.Arguments.Count > 0 Then
    If LCase(WScript.Arguments(0)) = "/minimized" Then extra = " -Minimized"
End If
' conhost --headless keeps PowerShell from opening a Windows Terminal tab.
shell.Run "conhost.exe --headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & _
    folder & "\QuadCast-Control.ps1""" & extra, 0, False
