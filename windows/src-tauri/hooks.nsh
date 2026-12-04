SetCompressorDictSize 32

!macro NSIS_HOOK_POSTINSTALL
  WriteRegStr HKCU "Software\Classes\nsvault" "" "URL:NS Vault"
  WriteRegStr HKCU "Software\Classes\nsvault" "URL Protocol" ""
  WriteRegStr HKCU "Software\Classes\nsvault\shell\open\command" "" '"$INSTDIR\nsvault-preview.exe" "%1"'
!macroend

!macro NSIS_HOOK_PREUNINSTALL
  ReadRegStr $0 HKCU "Software\Classes\nsvault\shell\open\command" ""
  StrCmp $0 '"$INSTDIR\nsvault-preview.exe" "%1"' 0 +2
  DeleteRegKey HKCU "Software\Classes\nsvault"
!macroend
