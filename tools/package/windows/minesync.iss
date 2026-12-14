; Per-user installer of MineSync (Inno Setup 6.3+). It is compiled by
; tools/package/windows/installer.sh, which passes with /D:
;   AppVersion, AppBaseVersion, StageDir (MineSync.exe and MineSync.ico),
;   VersionDir (version folder with .manifest.json), LicenseFile,
;   OutputDir, OutputBaseName, AppAumid.
;
; No administrator rights: everything in %LOCALAPPDATA%\MineSync, so the
; automatic update (launcher + versions\) never asks for UAC.

#ifndef AppVersion
  #error "manca /DAppVersion"
#endif

[Setup]
; Fixed AppId: it ties updates and uninstallation together.
AppId={{D4F660C6-60AA-4017-8B77-7780C160F4EA}
AppName=MineSync
AppVersion={#AppVersion}
AppVerName=MineSync {#AppVersion}
AppPublisher=MineSync
VersionInfoVersion={#AppBaseVersion}
VersionInfoProductName=MineSync
VersionInfoDescription=MineSync Setup
DefaultDirName={localappdata}\MineSync
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
PrivilegesRequired=lowest
UsedUserAreasWarning=no
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; Windows 10 22H2 (build 19045) or later.
MinVersion=10.0.19045
OutputDir={#OutputDir}
OutputBaseFilename={#OutputBaseName}
SetupIconFile={#StageDir}\MineSync.ico
UninstallDisplayIcon={app}\MineSync.ico
UninstallDisplayName=MineSync
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
; Closes launcher and app if they are open (files in use to replace).
CloseApplications=yes
RestartApplications=no
ShowLanguageDialog=auto

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "it"; MessagesFile: "compiler:Languages\Italian.isl"

[CustomMessages]
en.RemoveUserData=Also remove your MineSync settings?%n%n%1%n%nYour Minecraft worlds and server folders are not touched. Choose No to keep the settings for a future installation.
it.RemoveUserData=Rimuovere anche le impostazioni di MineSync?%n%n%1%n%nI mondi di Minecraft e le cartelle dei server non vengono toccati. Scegli No per tenere le impostazioni per una prossima installazione.

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[InstallDelete]
; Reinstalling the same version starts from a clean folder.
Type: filesandordirs; Name: "{app}\versions\{#AppVersion}"

[Files]
Source: "{#StageDir}\MineSync.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\MineSync.ico"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#LicenseFile}"; DestDir: "{app}"; DestName: "LICENSE.txt"; Flags: ignoreversion
Source: "{#VersionDir}\*"; DestDir: "{app}\versions\{#AppVersion}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
; The Start menu shortcut points to the launcher and carries the toast AUMID:
; local_notifier looks for exactly %APPDATA%\...\Start Menu\Programs\MineSync.lnk.
Name: "{userprograms}\MineSync"; Filename: "{app}\MineSync.exe"; WorkingDir: "{app}"; IconFilename: "{app}\MineSync.ico"; AppUserModelID: "{#AppAumid}"
Name: "{userdesktop}\MineSync"; Filename: "{app}\MineSync.exe"; WorkingDir: "{app}"; IconFilename: "{app}\MineSync.ico"; Tasks: desktopicon

[Run]
Filename: "{app}\MineSync.exe"; Description: "{cm:LaunchProgram,MineSync}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; Everything the launcher and app write into the install folder:
; versions\, state.json, lock, launcher.log, run\, downloads\.
Type: filesandordirs; Name: "{app}"

[Code]
const
  RunKey = 'Software\Microsoft\Windows\CurrentVersion\Run';

// state.json of the launcher (apps/launcher/lib/src/install.dart): the version
// just installed becomes the current one, even over an older or newer
// installation (whoever installs by hand chooses that version). Written to a
// temporary file and then renamed; if missing, the launcher adopts the newest
// version present in versions\.
procedure WriteInstallState();
var
  Path, Tmp, S: String;
begin
  Path := ExpandConstant('{app}\state.json');
  Tmp := Path + '.tmp';
  S := '{' + #13#10 +
       '  "schema": 1,' + #13#10 +
       '  "current": "{#AppVersion}",' + #13#10 +
       '  "previous": null,' + #13#10 +
       '  "pending": null,' + #13#10 +
       '  "pendingAttempts": 0,' + #13#10 +
       '  "bad": []' + #13#10 +
       '}';
  if SaveStringToFile(Tmp, S, False) then
  begin
    DeleteFile(Path);
    if not RenameFile(Tmp, Path) then
      Log('state.json not updated');
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then
    WriteInstallState();
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Data: String;
begin
  if CurUninstallStep = usUninstall then
    // Start with Windows set by the app (apps/desktop/lib/src/platform/autostart.dart).
    RegDeleteValue(HKEY_CURRENT_USER, RunKey, 'MineSync');
  if CurUninstallStep = usPostUninstall then
  begin
    // App settings (packages/ms_core/lib/src/config.dart): asked about
    // first; in silent mode they stay.
    Data := ExpandConstant('{userappdata}\MineSync');
    if DirExists(Data) and (not UninstallSilent) then
      if MsgBox(FmtMessage(CustomMessage('RemoveUserData'), [Data]), mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
        DelTree(Data, True, True, True);
  end;
end;
