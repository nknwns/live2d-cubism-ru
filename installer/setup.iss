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

function EditorVersion(const Folder: String): String;
var
  Lines: TArrayOfString;
  Index: Integer;
  Prefix: String;
begin
  Result := '';
  Prefix := 'rem Live2D Cubism ver ';
  if not FileExists(AddBackslash(Folder) + 'app\lib\Live2D_Cubism.jar') then exit;
  if not FileExists(AddBackslash(Folder) + 'app\jre\bin\javaw.exe') then exit;
  if not LoadStringsFromFile(AddBackslash(Folder) + 'CubismEditor5.bat', Lines) then exit;
  for Index := 0 to GetArrayLength(Lines) - 1 do
    if Pos(Prefix, Lines[Index]) = 1 then
    begin
      Result := Trim(Copy(Lines[Index], Length(Prefix) + 1, MaxInt));
      exit;
    end;
end;

function Supported(const Version: String): Boolean;
begin
  Result := (Version <> '') and (Pos('|' + Version + '|', '{#SupportedVersions}') > 0);
end;

function RegistryEditor(Root: Integer): String;
var
  Keys: TArrayOfString;
  Index: Integer;
  Key, Name, Folder, Icon: String;
  Comma: Integer;
  Prefix: String;
begin
  Result := '';
  Prefix := 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall';
  if not RegGetSubkeyNames(Root, Prefix, Keys) then exit;
  for Index := 0 to GetArrayLength(Keys) - 1 do
  begin
    Key := Prefix + '\' + Keys[Index];
    if not RegQueryStringValue(Root, Key, 'DisplayName', Name) then continue;
    if Pos('live2d cubism', Lowercase(Name)) <> 1 then continue;
    if not RegQueryStringValue(Root, Key, 'InstallLocation', Folder) or (Folder = '') then
    begin
      if not RegQueryStringValue(Root, Key, 'DisplayIcon', Icon) then continue;
      Comma := Pos(',', Icon);
      if Comma > 0 then Icon := Copy(Icon, 1, Comma - 1);
      Folder := ExtractFileDir(RemoveQuotes(Trim(Icon)));
    end;
    if Supported(EditorVersion(Folder)) then
    begin
      Result := Folder;
      exit;
    end;
  end;
end;

function DetectEditor(): String;
begin
  Result := RegistryEditor(HKCU);
  if Result = '' then Result := RegistryEditor(HKLM64);
  if Result = '' then Result := RegistryEditor(HKLM32);
  if Result = '' then Result := ExpandConstant('{autopf64}\Live2D Cubism 5.3');
end;

function EditorError(): String;
var
  Version: String;
begin
  Result := '';
  Version := EditorVersion(EditorPage.Values[0]);
  if Version = '' then
    Result := 'Укажите папку установленного Cubism Editor с файлом CubismEditor5.exe.'
  else if not Supported(Version) then
    Result := 'Cubism ' + Version + ' пока не поддерживается. Проверенные версии перечислены на странице релиза.';
end;

procedure InitializeWizard();
var
  Folder: String;
begin
  EditorPage := CreateInputDirPage(
    wpWelcome, 'Папка Live2D Cubism Editor',
    'Русский интерфейс для уже установленного редактора',
    'Проверьте выбранную папку. Перевод будет создан на этом компьютере с помощью нейросети OPUS-MT.',
    False, '');
  EditorPage.Add('Папка редактора');
  Folder := ExpandConstant('{param:CUBISM|}');
  if Folder = '' then Folder := DetectEditor();
  EditorPage.Values[0] := Folder;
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
