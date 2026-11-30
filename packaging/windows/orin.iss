; Inno Setup script for the Windows build.
;
; Source only: this needs `flutter build windows --release` first (Visual Studio
; with the C++ workload), then ISCC.exe. Neither exists in the sandbox this was
; written in, so the script is verified by inspection, not by a build.
;
;   flutter build windows --release
;   iscc packaging\windows\orin.iss

#define AppName "Orin Tube"
#define AppExe "orintube.exe"
#define AppId "{{7E1B4C0A-4A2E-4E4B-9E3F-0C4D6E2F1A55}"
#define AppVersion "0.1.0"

[Setup]
AppId={#AppId}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher=Orin
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
UninstallDisplayIcon={app}\{#AppExe}
OutputDir=..\..\build\windows\installer
OutputBaseFilename=OrinTube-{#AppVersion}-setup
Compression=lzma2/max
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
WizardStyle=modern
; The app registers a URL scheme, so it needs a per-user or per-machine install
; that the shell can find.
ChangesAssociations=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Shortcuts:"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; \
  Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{group}\Uninstall {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "Launch {#AppName}"; \
  Flags: nowait postinstall skipifsilent

[Registry]
Root: HKA; Subkey: "Software\Classes\orintube"; ValueType: string; \
  ValueName: ""; ValueData: "URL:Orin Tube"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\orintube"; ValueType: string; \
  ValueName: "URL Protocol"; ValueData: ""
Root: HKA; Subkey: "Software\Classes\orintube\shell\open\command"; \
  ValueType: string; ValueName: ""; ValueData: """{app}\{#AppExe}"" ""%1"""
