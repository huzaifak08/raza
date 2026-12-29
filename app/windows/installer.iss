; Builds raza-setup.exe with Inno Setup (.github/workflows/windows.yml):
;   iscc /DVersion=0.2.1 app\windows\installer.iss
; Installs for the current user only, so nobody needs administrator rights.
#ifndef Version
  #error Pass the version with /DVersion=
#endif

[Setup]
AppId={{6B0B7C0E-3C0B-4F59-9C7B-0D5A1F6E2A41}
AppName=Raza
AppVersion={#Version}
AppPublisher=Raza
AppPublisherURL=https://raza.huzaifakhan.com
DefaultDirName={localappdata}\Programs\Raza
PrivilegesRequired=lowest
DisableProgramGroupPage=yes
DisableDirPage=yes
DisableReadyPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; The oldest Windows that can leave the cursors out of the shared video.
MinVersion=10.0.19041
CloseApplications=force
RestartApplications=no
SetupIconFile=runner\resources\app_icon.ico
UninstallDisplayIcon={app}\raza.exe
UninstallDisplayName=Raza
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
OutputDir=..\build
OutputBaseFilename=raza-setup

[InstallDelete]
; Files that a newer version no longer has.
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs

[Tasks]
Name: desktop; Description: "Put Raza on the desktop"

[Icons]
Name: "{autoprograms}\Raza"; Filename: "{app}\raza.exe"
Name: "{autodesktop}\Raza"; Filename: "{app}\raza.exe"; Tasks: desktop

[Registry]
; "Open in the app" on the website.
Root: HKCU; Subkey: "Software\Classes\raza"; ValueType: string; ValueData: "URL:Raza"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\raza"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\raza\shell\open\command"; ValueType: string; ValueData: """{app}\raza.exe"" ""%1"""

[Run]
; Also after an update, which runs without questions.
Filename: "{app}\raza.exe"; Description: "Open Raza"; Flags: nowait postinstall
