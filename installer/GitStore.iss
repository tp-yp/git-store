; Installs for the current user only, so no administrator password is needed.
[Setup]
AppId={{6E0F3F0B-9B0D-4C57-8B7E-1C3C5C0A7D11}
AppName=GitStore
AppVersion={#Version}
AppPublisher=tp-yp
DefaultDirName={localappdata}\Programs\GitStore
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\out
OutputBaseFilename=GitStore-{#Version}-windows-x64-setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\GitStore.exe
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
; Closing the window only hides the app, so an update has to end it.
CloseApplications=force

[Languages]
Name: "he"; MessagesFile: "compiler:Languages\Hebrew.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs

[Icons]
Name: "{autoprograms}\GitStore"; Filename: "{app}\GitStore.exe"
Name: "{autodesktop}\GitStore"; Filename: "{app}\GitStore.exe"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "GitStore"; Flags: uninsdeletevalue

[Run]
Filename: "{app}\GitStore.exe"; Description: "{cm:LaunchProgram,GitStore}"; Flags: nowait postinstall skipifsilent
