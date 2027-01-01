; Instalador do Cenaria para Windows. Instala só para o usuário atual, sem pedir administrador.
; Uso: makensis -DVERSION=<n> -DSRC=<pasta com Cenaria.exe e ffmpeg.exe> -DOUT=<arquivo> cenaria.nsi
Unicode true
!include "MUI2.nsh"

!define MUI_ICON "..\app\branding\cenaria.ico"
!define MUI_UNICON "..\app\branding\cenaria.ico"

Name "Cenaria"
OutFile "${OUT}"
InstallDir "$LOCALAPPDATA\Programs\Cenaria"
InstallDirRegKey HKCU "Software\Cenaria" "InstallDir"
RequestExecutionLevel user
SetCompressor /SOLID lzma
BrandingText "Cenaria"

!define MUI_FINISHPAGE_RUN "$INSTDIR\Cenaria.exe"
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "PortugueseBR"
!insertmacro MUI_LANGUAGE "English"
!insertmacro MUI_LANGUAGE "Spanish"

VIProductVersion "0.1.${VERSION}.0"
VIAddVersionKey "ProductName" "Cenaria"
VIAddVersionKey "CompanyName" "Cenaria"
VIAddVersionKey "FileDescription" "Cenaria"
VIAddVersionKey "FileVersion" "0.1.${VERSION}.0"
VIAddVersionKey "LegalCopyright" "Cenaria"

Section "Cenaria"
  SetOutPath "$INSTDIR"
  File /r "${SRC}\*.*"
  SetOutPath "$INSTDIR\licencas"
  File "licencas\terceiros.txt"
  SetOutPath "$INSTDIR"
  WriteRegStr HKCU "Software\Cenaria" "InstallDir" "$INSTDIR"
  WriteUninstaller "$INSTDIR\Desinstalar.exe"
  CreateDirectory "$SMPROGRAMS\Cenaria"
  CreateShortcut "$SMPROGRAMS\Cenaria\Cenaria.lnk" "$INSTDIR\Cenaria.exe"
  CreateShortcut "$DESKTOP\Cenaria.lnk" "$INSTDIR\Cenaria.exe"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Cenaria" "DisplayName" "Cenaria"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Cenaria" "DisplayIcon" "$INSTDIR\Cenaria.exe"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Cenaria" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Cenaria" "Publisher" "Cenaria"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Cenaria" "UninstallString" "$\"$INSTDIR\Desinstalar.exe$\""
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Cenaria" "NoModify" 1
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Cenaria" "NoRepair" 1
  ; avisa o Explorer para redesenhar os ícones (os atalhos antigos guardam o anterior em cache)
  System::Call 'shell32::SHChangeNotify(i 0x08000000, i 0, p 0, p 0)'
SectionEnd

; Tira o programa. Os projetos e as gravações ficam (em %APPDATA%\Cenaria).
Section "Uninstall"
  RMDir /r "$INSTDIR"
  Delete "$SMPROGRAMS\Cenaria\Cenaria.lnk"
  RMDir "$SMPROGRAMS\Cenaria"
  Delete "$DESKTOP\Cenaria.lnk"
  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Cenaria"
  DeleteRegKey HKCU "Software\Cenaria"
SectionEnd
