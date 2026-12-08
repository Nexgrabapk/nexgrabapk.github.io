; NexGrab Windows installer (Inno Setup) - GitHub Actions par banta hai
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

[Setup]
AppId={{6F1B7E2A-4C1D-4B8E-9A7F-0A1B2C3D4E5F}
AppName=NexGrab
AppVersion={#AppVersion}
AppPublisher=WSNex
AppPublisherURL=https://nexgrabapk.github.io
DefaultDirName={autopf}\NexGrab
DefaultGroupName=NexGrab
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir=..\..\dist
OutputBaseFilename=NexGrab-Windows-Setup
SetupIconFile=..\windows_icon\app_icon.ico
UninstallDisplayIcon={app}\nexgrab.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesInstallIn64BitMode=x64compatible
; Chalti NexGrab (tray) ko update se pehle band karo
CloseApplications=force
RestartApplications=no

[Tasks]
Name: "desktopicon"; Description: "Desktop par icon"; GroupDescription: "Shortcuts:"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\NexGrab"; Filename: "{app}\nexgrab.exe"
Name: "{autodesktop}\NexGrab"; Filename: "{app}\nexgrab.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\nexgrab.exe"; Description: "NexGrab abhi kholo"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "taskkill"; Parameters: "/F /T /IM nexgrab.exe"; Flags: runhidden; RunOnceId: "KillNexGrab"
Filename: "taskkill"; Parameters: "/F /IM tor.exe"; Flags: runhidden; RunOnceId: "KillTor"
Filename: "reg"; Parameters: "delete HKCU\Software\Microsoft\Windows\CurrentVersion\Run /v NexGrab /f"; Flags: runhidden; RunOnceId: "NoAutostart"
