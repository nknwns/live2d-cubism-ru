#define SupportedVersions "|5.3.05|"
[Setup]
AppName=TestDetect
AppVersion=1
PrivilegesRequired=lowest
CreateAppDir=no
Uninstallable=no
OutputDir=..\build
OutputBaseFilename=TestDetect

[Code]
#include "..\installer\detect.iss"

procedure Fixture(Path, Version: String);
begin
  ForceDirectories(Path + '\app\lib');
  ForceDirectories(Path + '\app\jre\bin');
  SaveStringToFile(Path + '\CubismEditor5.exe', '', False);
  SaveStringToFile(Path + '\app\lib\Live2D_Cubism.jar', '', False);
  SaveStringToFile(Path + '\app\jre\bin\javaw.exe', '', False);
  SaveStringToFile(Path + '\CubismEditor5.bat', 'rem Live2D Cubism ver ' + Version, False);
end;

procedure Expect(Path, Scenario: String);
begin
  if CompareText(CompatibleFolder, Path) <> 0 then
    RaiseException(Scenario + ': unexpected folder ' + CompatibleFolder);
  Log('PASS ' + Scenario);
  CompatibleFolder := '';
end;

procedure InitializeWizard();
var
  Base, Folder, Old, Key, Prefix, Menu: String;
begin
  Base := ExpandConstant('{tmp}');
  Folder := Base + '\Live2D Cubism, тест';
  Old := Base + '\Live2D Cubism 5.2';
  Fixture(Old, '5.2.00');
  ConsiderFolder(Old, 'old');
  if OtherFolder <> Old then RaiseException('Missing unsupported version');
  ConsiderFolder(Base, 'empty');
  Expect('', 'no compatible editor');
  Fixture(Folder, '5.3.05');
  ScanFolder(Base, EditorFolders);
  Expect(Folder, 'directory');
  ConsiderCommand('"' + Folder + '\CubismEditor5.exe",0');
  Expect(Folder, 'quoted icon');
  Prefix := 'Software\CubismRussianTest-' + ExtractFileName(Base);
  if RegKeyExists(HKCU, Prefix) then RaiseException('Fixture already exists');
  Key := Prefix + '\Live2D';
  try
    RegWriteStringValue(HKCU, Key, 'DisplayName', 'Live2D Cubism 5.3.05');
    RegWriteStringValue(HKCU, Key, 'InstallLocation', Old);
    RegWriteStringValue(HKCU, Key, 'DisplayIcon', Base + '\missing.exe');
    RegWriteStringValue(HKCU, Key, 'UninstallString', Folder + '\uninst.exe /S');
    RegistryEditor(HKCU, Prefix);
    Expect(Folder, 'invalid location and icon with valid uninstaller');
  finally
    RegDeleteKeyIncludingSubkeys(HKCU, Prefix);
  end;
  Menu := Base + '\Live2D Cubism Menu';
  ForceDirectories(Menu);
  CreateShellLink(Menu + '\Live2D Cubism Editor.lnk', '', Folder + '\CubismEditor5.exe', '', Folder, '', 0, SW_SHOWNORMAL);
  ScanFolder(Base, MenuFolders);
  Expect(Folder, 'start menu shortcut');
  DeleteFile(Folder + '\app\jre\bin\javaw.exe');
  ConsiderFolder(Folder, 'incomplete');
  Expect('', 'missing runtime');
  Log('Actual detection: ' + DetectEditor());
end;
