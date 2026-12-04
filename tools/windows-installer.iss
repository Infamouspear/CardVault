#ifndef AppVersion
#define AppVersion "0.1.3"
#endif
#ifndef BuildNumber
#define BuildNumber "7"
#endif
#ifndef ReleaseRoot
#define ReleaseRoot "..\build\windows\x64\runner\Release"
#endif
#ifndef OutputRoot
#define OutputRoot "..\dist"
#endif
[Setup]
AppId={{C267CC8C-704A-4C5A-9358-B3FD41C310A3}
AppName=CardVault
AppVersion={#AppVersion}
AppPublisher=Infamouspear
AppPublisherURL=https://github.com/Infamouspear/CardVault
AppUpdatesURL=https://github.com/Infamouspear/CardVault/releases
DefaultDirName={localappdata}\Programs\CardVault
DefaultGroupName=CardVault
PrivilegesRequired=lowest
UsePreviousAppDir=yes
DisableProgramGroupPage=yes
OutputDir={#OutputRoot}
OutputBaseFilename=CardVault-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
VersionInfoVersion={#AppVersion}.{#BuildNumber}
UninstallDisplayIcon={app}\cardvault.exe
[Files]
Source: "{#ReleaseRoot}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
[Icons]
Name: "{group}\CardVault"; Filename: "{app}\cardvault.exe"; WorkingDir: "{app}"
[Run]
Filename: "{app}\cardvault.exe"; Description: "Open CardVault"; Flags: nowait postinstall skipifsilent
[Code]
function InitializeSetup(): Boolean;
begin
  // Setup never uninstalls the old app and never removes its external vault.
  Result := True;
end;
