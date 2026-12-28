; Live2D Cubism RU installer. Build through scripts/build.ps1.
#define AppName "Live2D Cubism — Русский"
[Setup]
AppId={{799BEC6F-C9A3-4445-B929-65FA5F57F18E}
AppName={#AppName}
AppVersion={#ReleaseVersion}
AppPublisher=nknwns
AppPublisherURL=https://github.com/nknwns/live2d-cubism-ru
AppSupportURL=https://github.com/nknwns/live2d-cubism-ru/issues
AppUpdatesURL=https://github.com/nknwns/live2d-cubism-ru/releases/latest
DefaultDirName={localappdata}\CubismRussian
DefaultGroupName={#AppName}
DisableDirPage=yes
DisableProgramGroupPage=yes
AllowNoIcons=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
MinVersion=10.0
WizardStyle=modern
Compression=lzma2/fast
SolidCompression=yes
OutputDir=..\release
OutputBaseFilename=Live2D-Cubism-RU-{#ReleaseVersion}-win-x64
UninstallDisplayName={#AppName}
UninstallDisplayIcon={app}\CubismRussian.exe
CloseApplications=no

[Languages]
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[Tasks]
Name: "desktopicon"; Description: "Создать ярлык на рабочем столе"

[Files]
Source: "..\dist\CubismRussian\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\build\model\*"; DestDir: "{app}\model"; Flags: ignoreversion
Source: "..\THIRD-PARTY.md"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\CubismRussian.exe"; WorkingDir: "{app}"
Name: "{group}\Live2D Cubism — English"; Filename: "{app}\CubismRussian.exe"; Parameters: "launch --english"; WorkingDir: "{app}"
Name: "{userdesktop}\{#AppName}"; Filename: "{app}\CubismRussian.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\CubismRussian.exe"; Description: "Запустить Live2D Cubism с русским интерфейсом"; Flags: postinstall nowait skipifsilent

[UninstallDelete]
Type: filesandordirs; Name: "{app}\generated"

[Code]
var
  EditorPage: TInputDirWizardPage;

#include "detect.iss"

function EditorError(): String;
var
  Version: String;
begin
  Result := '';
  EditorPage.Values[0] := RemoveQuotes(Trim(EditorPage.Values[0]));
  Version := EditorVersion(EditorPage.Values[0]);
  if Version = '' then
    Result := 'Укажите папку установленного Cubism Editor с файлом CubismEditor5.exe.'
  else if not Supported(Version) then
    Result := 'Cubism ' + Version + ' пока не поддерживается. Проверенные версии перечислены на странице релиза.';
end;

procedure InitializeWizard();
var
  Folder, Hint: String;
begin
  Folder := ExpandConstant('{param:CUBISM|}');
  if Folder = '' then Folder := DetectEditor();
  if Folder = '' then
    Hint := 'Редактор не найден. Нажмите «Обзор» и выберите папку с CubismEditor5.exe.'
  else if EditorVersion(Folder) = '' then
    Hint := 'Проверьте путь к папке с CubismEditor5.exe.'
  else if not Supported(EditorVersion(Folder)) then
    Hint := 'Найден Cubism ' + EditorVersion(Folder) + '. Эта версия пока не поддерживается.'
  else
    Hint := 'Найден Cubism Editor ' + EditorVersion(Folder) + '. Проверьте папку редактора.';
  EditorPage := CreateInputDirPage(
    wpWelcome, 'Папка Live2D Cubism Editor',
    'Русский интерфейс для уже установленного редактора',
    Hint + #13#10 + 'Перевод создаётся локально с помощью нейросети OPUS-MT.',
    False, '');
  EditorPage.Add('Папка редактора');
  EditorPage.Values[0] := Folder;
  Log('Cubism selection: ' + Folder);
end;

procedure RegisterPreviousData(PreviousDataKey: Integer);
begin
  SetPreviousData(PreviousDataKey, 'EditorFolder', EditorPage.Values[0]);
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var
  Error: String;
begin
  Result := True;
  if CurPageID <> EditorPage.ID then exit;
  Error := EditorError();
  if Error <> '' then
  begin
    MsgBox(Error, mbError, MB_OK);
    Result := False;
  end;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := EditorError();
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ExitCode: Integer;
begin
  if CurStep <> ssPostInstall then exit;
  WizardForm.StatusLabel.Caption := 'Перевод интерфейса. Первый запуск модели может занять несколько минут…';
  WizardForm.FilenameLabel.Caption := '';
  if not Exec(ExpandConstant('{app}\CubismRussian.exe'),
    'install "' + RemoveBackslashUnlessRoot(EditorPage.Values[0]) + '"',
    ExpandConstant('{app}'), SW_HIDE, ewWaitUntilTerminated, ExitCode) or (ExitCode <> 0) then
    RaiseException('Не удалось создать языковой пакет. Подробности в файле generated\error.log в папке русификатора.');
end;
