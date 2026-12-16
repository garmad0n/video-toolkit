' Runs reveal-watcher.ps1 fully hidden (window style 0), so Windows Terminal does not show a window.
' Used by Scheduled Task VideoToolkitRevealWatcher at logon.
Option Explicit
Dim sh, fso, dir, cmd
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
cmd = "powershell.exe -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File """ & dir & "\reveal-watcher.ps1"""
sh.Run cmd, 0, False
