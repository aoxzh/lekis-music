; Per-user Windows installer for the Flutter desktop build.
;
; release.yml compiles it after `flutter build windows --release`:
;   ISCC.exe /DVersion=0.2.2 /DLekisPayloadDir=<Release dir> /DLekisOutDir=<dist dir> tools\lekis-installer.iss
;
; Installing under %LOCALAPPDATA% keeps the install directory writable, which is
; what the in-app updater needs for its in-place replace. The portable zip stays
; available for people who do not want an installer.

#ifndef Version
  #define Version "0.0.0"
#endif

#ifndef LekisPayloadDir
  #error LekisPayloadDir must be defined
#endif

#ifndef LekisOutDir
  #define LekisOutDir "dist"
#endif

[Setup]
AppId={{8E4C2E7A-3B1D-4A6F-9C5E-2D7B1F0A6C93}
AppName=Lekis Music
AppVersion={#Version}
AppVerName=Lekis Music {#Version}
AppPublisher=Lekis Music
AppPublisherURL=https://github.com/aoxzh/lekis-music
AppSupportURL=https://github.com/aoxzh/lekis-music/issues
AppUpdatesURL=https://github.com/aoxzh/lekis-music/releases
DefaultDirName={localappdata}\Programs\Lekis
DefaultGroupName=Lekis Music
DisableProgramGroupPage=yes
LicenseFile=..\LICENSE
SetupIconFile=..\app\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\lekis.exe
UninstallDisplayName={code:GetLocalizedAppName}
OutputDir={#LekisOutDir}
OutputBaseFilename=lekis-{#Version}-windows-x64-setup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
MinVersion=10.0
AppMutex=Local\dev.lekis.music.SingleInstance
CloseApplications=yes
RestartApplications=no
ChangesAssociations=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#LekisPayloadDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{code:GetLocalizedAppName}"; Filename: "{app}\lekis.exe"
Name: "{group}\{code:GetLocalizedUninstallName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{code:GetLocalizedAppName}"; Filename: "{app}\lekis.exe"; Tasks: desktopicon

[Registry]
; Per-user audio file associations & Default Apps registration (no admin UAC required).
Root: HKCU; Subkey: "Software\Classes\LekisMusic.Audio"; ValueType: string; ValueData: "Lekis Music Audio File"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\LekisMusic.Audio\DefaultIcon"; ValueType: string; ValueData: """{app}\lekis.exe"",0"
Root: HKCU; Subkey: "Software\Classes\LekisMusic.Audio\shell\open"; ValueType: string; ValueData: "Play with Lekis Music"
Root: HKCU; Subkey: "Software\Classes\LekisMusic.Audio\shell\open\command"; ValueType: string; ValueData: """{app}\lekis.exe"" ""%1"""

Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe"; ValueType: string; ValueName: "FriendlyAppName"; ValueData: "Lekis Music"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe\shell\open\command"; ValueType: string; ValueData: """{app}\lekis.exe"" ""%1"""

Root: HKCU; Subkey: "Software\LekisMusic\Capabilities"; ValueType: string; ValueName: "ApplicationName"; ValueData: "Lekis Music"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\LekisMusic\Capabilities"; ValueType: string; ValueName: "ApplicationDescription"; ValueData: "Hi-Fi music player for local libraries and media servers"
Root: HKCU; Subkey: "Software\RegisteredApplications"; ValueType: string; ValueName: "Lekis Music"; ValueData: "Software\LekisMusic\Capabilities"; Flags: uninsdeletevalue

Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe\SupportedTypes"; ValueType: string; ValueName: ".mp3"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe\SupportedTypes"; ValueType: string; ValueName: ".flac"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe\SupportedTypes"; ValueType: string; ValueName: ".m4a"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe\SupportedTypes"; ValueType: string; ValueName: ".aac"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe\SupportedTypes"; ValueType: string; ValueName: ".wav"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe\SupportedTypes"; ValueType: string; ValueName: ".ogg"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe\SupportedTypes"; ValueType: string; ValueName: ".opus"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe\SupportedTypes"; ValueType: string; ValueName: ".aiff"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe\SupportedTypes"; ValueType: string; ValueName: ".aif"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe\SupportedTypes"; ValueType: string; ValueName: ".ape"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe\SupportedTypes"; ValueType: string; ValueName: ".wv"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe\SupportedTypes"; ValueType: string; ValueName: ".tta"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe\SupportedTypes"; ValueType: string; ValueName: ".dsf"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe\SupportedTypes"; ValueType: string; ValueName: ".dff"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe\SupportedTypes"; ValueType: string; ValueName: ".wma"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe\SupportedTypes"; ValueType: string; ValueName: ".mka"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\Applications\lekis.exe\SupportedTypes"; ValueType: string; ValueName: ".caf"; ValueData: ""

Root: HKCU; Subkey: "Software\Classes\.mp3\OpenWithProgids"; ValueType: string; ValueName: "LekisMusic.Audio"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.flac\OpenWithProgids"; ValueType: string; ValueName: "LekisMusic.Audio"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.m4a\OpenWithProgids"; ValueType: string; ValueName: "LekisMusic.Audio"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.aac\OpenWithProgids"; ValueType: string; ValueName: "LekisMusic.Audio"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.wav\OpenWithProgids"; ValueType: string; ValueName: "LekisMusic.Audio"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.ogg\OpenWithProgids"; ValueType: string; ValueName: "LekisMusic.Audio"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.opus\OpenWithProgids"; ValueType: string; ValueName: "LekisMusic.Audio"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.aiff\OpenWithProgids"; ValueType: string; ValueName: "LekisMusic.Audio"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.aif\OpenWithProgids"; ValueType: string; ValueName: "LekisMusic.Audio"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.ape\OpenWithProgids"; ValueType: string; ValueName: "LekisMusic.Audio"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.wv\OpenWithProgids"; ValueType: string; ValueName: "LekisMusic.Audio"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.tta\OpenWithProgids"; ValueType: string; ValueName: "LekisMusic.Audio"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.dsf\OpenWithProgids"; ValueType: string; ValueName: "LekisMusic.Audio"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.dff\OpenWithProgids"; ValueType: string; ValueName: "LekisMusic.Audio"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.wma\OpenWithProgids"; ValueType: string; ValueName: "LekisMusic.Audio"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.mka\OpenWithProgids"; ValueType: string; ValueName: "LekisMusic.Audio"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.caf\OpenWithProgids"; ValueType: string; ValueName: "LekisMusic.Audio"; ValueData: ""; Flags: uninsdeletevalue

Root: HKCU; Subkey: "Software\LekisMusic\Capabilities\FileAssociations"; ValueType: string; ValueName: ".mp3"; ValueData: "LekisMusic.Audio"
Root: HKCU; Subkey: "Software\LekisMusic\Capabilities\FileAssociations"; ValueType: string; ValueName: ".flac"; ValueData: "LekisMusic.Audio"
Root: HKCU; Subkey: "Software\LekisMusic\Capabilities\FileAssociations"; ValueType: string; ValueName: ".m4a"; ValueData: "LekisMusic.Audio"
Root: HKCU; Subkey: "Software\LekisMusic\Capabilities\FileAssociations"; ValueType: string; ValueName: ".aac"; ValueData: "LekisMusic.Audio"
Root: HKCU; Subkey: "Software\LekisMusic\Capabilities\FileAssociations"; ValueType: string; ValueName: ".wav"; ValueData: "LekisMusic.Audio"
Root: HKCU; Subkey: "Software\LekisMusic\Capabilities\FileAssociations"; ValueType: string; ValueName: ".ogg"; ValueData: "LekisMusic.Audio"
Root: HKCU; Subkey: "Software\LekisMusic\Capabilities\FileAssociations"; ValueType: string; ValueName: ".opus"; ValueData: "LekisMusic.Audio"
Root: HKCU; Subkey: "Software\LekisMusic\Capabilities\FileAssociations"; ValueType: string; ValueName: ".aiff"; ValueData: "LekisMusic.Audio"
Root: HKCU; Subkey: "Software\LekisMusic\Capabilities\FileAssociations"; ValueType: string; ValueName: ".aif"; ValueData: "LekisMusic.Audio"
Root: HKCU; Subkey: "Software\LekisMusic\Capabilities\FileAssociations"; ValueType: string; ValueName: ".ape"; ValueData: "LekisMusic.Audio"
Root: HKCU; Subkey: "Software\LekisMusic\Capabilities\FileAssociations"; ValueType: string; ValueName: ".wv"; ValueData: "LekisMusic.Audio"
Root: HKCU; Subkey: "Software\LekisMusic\Capabilities\FileAssociations"; ValueType: string; ValueName: ".tta"; ValueData: "LekisMusic.Audio"
Root: HKCU; Subkey: "Software\LekisMusic\Capabilities\FileAssociations"; ValueType: string; ValueName: ".dsf"; ValueData: "LekisMusic.Audio"
Root: HKCU; Subkey: "Software\LekisMusic\Capabilities\FileAssociations"; ValueType: string; ValueName: ".dff"; ValueData: "LekisMusic.Audio"
Root: HKCU; Subkey: "Software\LekisMusic\Capabilities\FileAssociations"; ValueType: string; ValueName: ".wma"; ValueData: "LekisMusic.Audio"
Root: HKCU; Subkey: "Software\LekisMusic\Capabilities\FileAssociations"; ValueType: string; ValueName: ".mka"; ValueData: "LekisMusic.Audio"
Root: HKCU; Subkey: "Software\LekisMusic\Capabilities\FileAssociations"; ValueType: string; ValueName: ".caf"; ValueData: "LekisMusic.Audio"

[Run]
Filename: "{app}\lekis.exe"; Description: "{code:GetLocalizedLaunchLabel}"; Flags: nowait postinstall skipifsilent

[Code]
function IsChineseUILanguage: Boolean;
begin
  { PRIMARYLANGID(GetUILanguage) == LANG_CHINESE (0x04) }
  Result := (GetUILanguage and $3FF) = $04;
end;

function GetLocalizedAppName(Param: String): String;
begin
  if IsChineseUILanguage then
    Result := #$6708#$5154#$97F3#$4E50
  else
    Result := 'Lekis Music';
end;

function GetLocalizedUninstallName(Param: String): String;
begin
  if IsChineseUILanguage then
    Result := #$5378#$8F7D' '#$6708#$5154#$97F3#$4E50
  else
    Result := 'Uninstall Lekis Music';
end;

function GetLocalizedLaunchLabel(Param: String): String;
begin
  if IsChineseUILanguage then
    Result := #$542F#$52A8' '#$6708#$5154#$97F3#$4E50
  else
    Result := 'Launch Lekis Music';
end;
