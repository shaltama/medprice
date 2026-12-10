; 医械智研 Windows 安装程序（Inno Setup 6）
; 用法：
;   1) 先执行 flutter build windows --release（或 tools\build_windows.ps1 -SkipInstaller）
;   2) ISCC.exe installer\windows\medprice_setup.iss
; 产物：dist\MedPrice-<版本>-windows-setup.exe

#define MyAppName "医械智研"
#define MyAppNameEn "MedPrice RAG"
; 版本号由 CI 通过 /DMyAppVersion=1.0.1 传入（读自 pubspec.yaml），
; 这里的默认值仅用于本地手动编译。
#ifndef MyAppVersion
  #define MyAppVersion "1.0.1"
#endif
#define MyAppPublisher "MedPrice"
#define MyAppExeName "medprice_rag.exe"
#define SourceDir "..\..\build\windows\x64\runner\Release"

[Setup]
AppId={{8F3C1A52-4E7B-4D2E-9C1F-2A5D7B6E9C10}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\{#MyAppNameEn}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
OutputDir=..\..\dist
OutputBaseFilename=MedPrice-{#MyAppVersion}-windows-setup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayIcon={app}\{#MyAppExeName}
; 数据目录（向量索引、SQLite）在用户 AppData 下，卸载时保留
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog

[Languages]
Name: "chinesesimplified"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; GroupDescription: "附加任务:"; Flags: checkedonce

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\卸载 {#MyAppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "立即启动 {#MyAppName}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; 仅清理安装目录内的缓存，不动用户数据
Type: filesandordirs; Name: "{app}\data"
