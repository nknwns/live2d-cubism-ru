function EditorVersion(const Folder: String): String;
var
  Lines: TArrayOfString;
  Index: Integer;
  Prefix: String;
begin
  Result := '';
  Prefix := 'rem Live2D Cubism ver ';
  if (Folder = '') or (Pos(';', Folder) > 0) then exit;
  if not FileExists(AddBackslash(Folder) + 'CubismEditor5.exe') then exit;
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

var
  CompatibleFolder, OtherFolder: String;

procedure ConsiderFolder(Folder, Source: String);
var
  Version: String;
begin
  if CompatibleFolder <> '' then exit;
  Folder := RemoveBackslashUnlessRoot(RemoveQuotes(Trim(Folder)));
  if (Length(Folder) < 3) or (Copy(Folder, 2, 2) <> ':\') then exit;
  Version := EditorVersion(Folder);
  if Version = '' then exit;
  Log('Cubism ' + Version + ' [' + Source + '] ' + Folder);
  if Supported(Version) then CompatibleFolder := Folder
  else if OtherFolder = '' then OtherFolder := Folder;
end;

procedure VendorEditor(Root: Integer);
var
  Folder: String;
begin
  if RegQueryStringValue(Root, 'Software\Live2D\Live2D Cubism', 'Install_Dir', Folder) then
    ConsiderFolder(Folder, 'Install_Dir');
end;

procedure ConsiderCommand(Command: String);
var
  Last: Integer;
begin
  Command := Trim(Command);
  if Copy(Command, 1, 1) = '"' then Delete(Command, 1, 1);
  Last := Pos('.exe', Lowercase(Command));
  if Last > 0 then
    ConsiderFolder(ExtractFileDir(Copy(Command, 1, Last + 3)), 'executable');
end;

procedure RegistryEditor(Root: Integer; Prefix: String);
var
  Keys: TArrayOfString;
  Index: Integer;
  Key, Name, Value: String;
begin
  if CompatibleFolder <> '' then exit;
  if not RegGetSubkeyNames(Root, Prefix, Keys) then exit;
  for Index := 0 to GetArrayLength(Keys) - 1 do
  begin
    if CompatibleFolder <> '' then exit;
    Key := Prefix + '\' + Keys[Index];
    if not RegQueryStringValue(Root, Key, 'DisplayName', Name) then continue;
    if Pos('live2d cubism', Lowercase(Name)) = 0 then continue;
    if RegQueryStringValue(Root, Key, 'InstallLocation', Value) then
      ConsiderFolder(Value, 'InstallLocation');
    if RegQueryStringValue(Root, Key, 'DisplayIcon', Value) then ConsiderCommand(Value);
    if RegQueryStringValue(Root, Key, 'UninstallString', Value) then ConsiderCommand(Value);
  end;
end;

type
  TScanKind = (EditorFolders, MenuFolders, Shortcuts);

procedure ScanFolder(Base: String; Kind: TScanKind);
var
  Entry: TFindRec;
  Path, Pattern: String;
  Shell, Link: Variant;
begin
  if CompatibleFolder <> '' then exit;
  Base := AddBackslash(Base);
  if Kind = Shortcuts then Pattern := '*Cubism*.lnk' else Pattern := 'Live2D Cubism*';
  if not FindFirst(Base + Pattern, Entry) then exit;
  try
    repeat
      Path := Base + Entry.Name;
      if Kind = Shortcuts then
      begin
        try
          Shell := CreateOleObject('WScript.Shell');
          Link := Shell.CreateShortcut(Path);
          Path := Link.TargetPath;
          if CompareText(ExtractFileName(Path), 'CubismEditor5.exe') = 0 then
            ConsiderFolder(ExtractFileDir(Path), 'shortcut');
        except
          Log('Cannot read shortcut: ' + Entry.Name);
        end;
      end
      else if (Entry.Attributes and FILE_ATTRIBUTE_DIRECTORY) <> 0 then
      begin
        if Kind = MenuFolders then ScanFolder(Path, Shortcuts)
        else ConsiderFolder(Path, 'directory');
      end;
      if CompatibleFolder <> '' then exit;
    until not FindNext(Entry);
  finally
    FindClose(Entry);
  end;
end;

function FixedDriveType(Path: String): Integer;
  external 'GetDriveTypeW@kernel32.dll stdcall';

function DetectEditor(): String;
var
  Prefix, Drive: String;
  I: Integer;
begin
  CompatibleFolder := '';
  OtherFolder := '';
  VendorEditor(HKLM32);
  VendorEditor(HKLM64);
  VendorEditor(HKCU32);
  VendorEditor(HKCU64);
  ConsiderFolder(GetPreviousData('EditorFolder', ''), 'previous installation');
  Prefix := 'Software\Microsoft\Windows\CurrentVersion\Uninstall';
  RegistryEditor(HKLM32, Prefix);
  RegistryEditor(HKLM64, Prefix);
  RegistryEditor(HKCU32, Prefix);
  RegistryEditor(HKCU64, Prefix);
  ScanFolder(ExpandConstant('{commonprograms}'), MenuFolders);
  ScanFolder(ExpandConstant('{userprograms}'), MenuFolders);
  ScanFolder(ExpandConstant('{commonprograms}'), Shortcuts);
  ScanFolder(ExpandConstant('{userprograms}'), Shortcuts);
  ScanFolder(ExpandConstant('{commondesktop}'), Shortcuts);
  ScanFolder(ExpandConstant('{userdesktop}'), Shortcuts);
  ScanFolder(ExpandConstant('{commonpf64}'), EditorFolders);
  ScanFolder(ExpandConstant('{commonpf32}'), EditorFolders);
  ScanFolder(ExpandConstant('{localappdata}\Programs'), EditorFolders);
  for I := 67 to 90 do
  begin
    if CompatibleFolder <> '' then break;
    Drive := Chr(I) + ':\';
    if FixedDriveType(Drive) <> 3 then continue;
    ScanFolder(Drive, EditorFolders);
    ScanFolder(Drive + 'Program Files', EditorFolders);
    ScanFolder(Drive + 'Program Files (x86)', EditorFolders);
  end;
  Result := CompatibleFolder;
  if Result = '' then Result := OtherFolder;
end;
