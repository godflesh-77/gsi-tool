
# ==============================================================================
# CLI flags
# ==============================================================================
# Accepted on both platforms: -Version -Help -Serial <id>|-Serial=<id>
# -Lang ru|-Lang=ru -StrictVersions (long/short forms).
# Unknown options are an error, not a silent no-op.
FORCE_LANG=""
SERIAL=""
STRICT_VERSIONS="no"
while [ $# -gt 0 ]; do
    case "$1" in
        -Version|--version|-v) echo "$TOOL_VERSION"; exit 0 ;;
        -Help|--help|-h)
            echo "GSI Flash Tool $TOOL_VERSION"
            echo "Build: $BUILD"
            echo "Usage: $0 [-Version] [-Help] [-Lang ru|en] [-Serial <id>] [-StrictVersions]"
            echo "Long forms: --version --help --lang=ru --serial=<id> --strict-versions"
            exit 0
            ;;
        -Lang|--lang)
            [ $# -ge 2 ] || { echo "Error: $1 requires a value (ru|en)" >&2; exit 1; }
            FORCE_LANG="$2"; shift 2 ;;
        --lang=*|-Lang=*) FORCE_LANG="${1#*=}"; shift ;;
        -Serial|--serial)
            [ $# -ge 2 ] || { echo "Error: $1 requires a value (device serial)" >&2; exit 1; }
            SERIAL="$2"; shift 2 ;;
        --serial=*|-Serial=*) SERIAL="${1#*=}"; shift ;;
        -StrictVersions|--strict-versions) STRICT_VERSIONS="yes"; shift ;;
        *) echo "Unknown option: $1 (try -Help)" >&2; exit 1 ;;
    esac
done

# ==============================================================================
# Architecture check
# ==============================================================================
ARCH=$(uname -m)
case "$ARCH" in
    x86_64|aarch64) : ;;
    *)
        echo "ERROR: Unsupported architecture: $ARCH"
        echo "Supported: x86_64, aarch64"
        exit 1
        ;;
esac

# ==============================================================================
# i18n
# ==============================================================================
declare -A MSG_EN MSG_RU

MSG_EN[MainMenuTitle]="GSI Flash Tool"
MSG_EN[LogFile]="Log"
MSG_EN[MenuCheckDev]="Check devices (ADB / Fastboot)"
MSG_EN[MenuFromAndroid]="Android  -> Fastbootd"
MSG_EN[MenuFromRecovery]="Recovery -> Fastbootd"
MSG_EN[MenuFromBoot]="Bootloader -> Fastbootd"
MSG_EN[MenuAlreadyFb]="Already in Fastbootd"
MSG_EN[ServiceMenu]="SERVICE MENU"
MSG_EN[Exit]="Exit"
MSG_EN[Input]="Input: "
MSG_EN[Back]="Back"
MSG_EN[ActiveSlotLine]="Active slot: %s  [A/B: %s]"

MSG_EN[ActionUpdate]="Update system"
MSG_EN[ActionReset]="Reset and flash (Full Wipe)"
MSG_EN[ActionSlot]="Flash to specified slot (A/B)"
MSG_EN[ActionSwitch]="Switch active slot"
MSG_EN[ActionDirty]="Dirty flash"

MSG_EN[Backing]="Backup /data via ADB stream"
MSG_EN[FlashingGki]="Flash GKI kernels (boot + vendor_boot)"
MSG_EN[EmergencyFix]="Emergency dual-slot restore"

MSG_EN[CheckingBl]="Checking bootloader state..."
MSG_EN[BlUnlocked]="Bootloader: UNLOCKED"
MSG_EN[BlLocked]="CRITICAL: Bootloader is LOCKED!"
MSG_EN[BlOemDisabled]="ERROR: OEM Unlock disabled in Android!"

MSG_EN[WaitAdb]="Waiting for ADB device"
MSG_EN[WaitFastboot]="Waiting for Fastboot device"
MSG_EN[Timeout]="[TIMEOUT]"
MSG_EN[Ok]="[OK]"

MSG_EN[Error]="ERROR"
MSG_EN[Warning]="WARNING"
MSG_EN[Cancel]="Cancelled."
MSG_EN[InvalidChoice]="Invalid choice."
MSG_EN[PressKey]="Press Enter to continue..."
MSG_EN[EnterConfirm]="Continue? (y/N): "
MSG_EN[EnterSlot]="Enter slot (a/b): "
MSG_EN[FlashOk]="Done."

MSG_EN[ToolCheck]="Tool version check"
MSG_EN[ToolMissing]="not found"
MSG_EN[VersionTooOld]="version too old (need >= %s)"
MSG_EN[VersionUnknown]="version unknown"
MSG_EN[ToolsWarn]="Some tools missing or too old. Basic operations may not work."
MSG_EN[StrictFail]="Strict version check enabled: aborting on version problems."

MSG_EN[FoundImg]="Found system image"
MSG_EN[NoSystemImg]="No system images found."
MSG_EN[ChooseImg]="Found multiple images. Choose one"
MSG_EN[ImgSuspect1]="WARNING: one or more images are suspiciously small (<100 MB)."
MSG_EN[ImgSuspect2]="         Typical GSI is 600 MB - 4 GB. File may be corrupted,"
MSG_EN[ImgSuspect3]="         incomplete, or not a system image at all."
MSG_EN[ContinueAnyway]="Continue anyway? (y/N): "

MSG_EN[Unpacking]="Unpacking: %s -> %s"
MSG_EN[UnpackFailed]="Unpack failed: %s"
MSG_EN[UnpackProgress]="unpack"
MSG_EN[Need7Zip]="Need 7-Zip for %s"

MSG_EN[RebuildSuper]="SUPER RECONSTRUCTION"
MSG_EN[RebootToFb]="Rebooting to Fastbootd..."
MSG_EN[NotInFbReboot]="Not in Fastbootd, reboot needed"
MSG_EN[TargetPart]="Target partition: %s"
MSG_EN[NewSize]="New size: %s bytes"
MSG_EN[NotTouching]="NOT touching: vendor / odm / vendor_dlkm / system_dlkm"
MSG_EN[SuperBigWarn]="WARNING: partition > 4 GB. MTK overflow possible."
MSG_EN[CreateFailed]="CRITICAL: create-logical-partition failed."
MSG_EN[CreateFailed2]="super left without system/product/system_ext. DO NOT REBOOT."

MSG_EN[ShaHeader]="SHA256 VERIFICATION:"
MSG_EN[ShaFileFound]="[INFO] Found .sha256 file."
MSG_EN[ShaPrompt]="Copy SHA256 hash from the release page and paste here (or Enter to skip)."
MSG_EN[ShaPromptShort]="Hash"
MSG_EN[ShaOk]="[SHA256] OK."
MSG_EN[ShaSkipNoHash]="[SHA256] Hash not recognized. Skipping."
MSG_EN[ShaSkipTooBig]="[SHA256] .sha256 too large. Skipping."
MSG_EN[ShaSkipErr]="[SHA256] Hash calculation error. Skipping."
MSG_EN[ShaSkipUser]="[SHA256] Check skipped by user."
MSG_EN[ShaMismatch]="SHA256 mismatch! Real: %s"
MSG_EN[ShaRiskPrompt]="Continue at your own risk? (y/N): "

MSG_EN[VbMissing]="WARNING: vbmeta.img not found. Bootloop possible."
MSG_EN[VbContinueNo]="Continue without vbmeta? (y/N): "
MSG_EN[VbInUserspace]="WARNING: You are in Fastbootd. vbmeta is a physical partition."
MSG_EN[VbFlashing]="Flashing vbmeta..."

MSG_EN[NotAb]="Device is not A/B."
MSG_EN[SetActiveWarn]="WARNING: you are in Fastbootd. set_active may not work on MTK."
MSG_EN[SetActiveTry]="Try anyway? (y/N): "
MSG_EN[CurrentSlotMsg]="Current slot: %s"
MSG_EN[SetActiveFail]="ERROR: set_active failed. On MTK use bootloader, not fastbootd."

MSG_EN[SelectBoot]="Select BOOT (kernel):"
MSG_EN[SelectVendor]="Select VENDOR_BOOT:"
MSG_EN[SelectStableBoot]="Stable BOOT image:"
MSG_EN[SelectStableVb]="Stable VENDOR_BOOT image:"
MSG_EN[FlashToSlot]="Flash to slot _%s? (y/N): "

MSG_EN[BackupTitle]="BACKUP /DATA VIA ADB STREAM"
MSG_EN[BackupWarning]="Ensure device is in recovery (e.g. OrangeFox) and /data is decrypted."
MSG_EN[BackupCriticalWarn]="NOTE: /data backup does NOT include IMEI, Wi-Fi/BT MAC, or Widevine keys."
MSG_EN[BackupCriticalHint]="      Those live in /persist, /nvram, /modemst*, /misc. Back them up separately from recovery."
MSG_EN[BackupMountOk]="Mount check output written to log."
MSG_EN[BackupMountAsk]="Is /data mounted and decrypted? (y/N): "
MSG_EN[BackupNoExcl]="tar does not support --exclude, doing full backup"
MSG_EN[BackupProgress]="Backup /data"
MSG_EN[BackupDone]="Backup OK: %s"
MSG_EN[BackupFailed]="Backup FAILED. See log:"
MSG_EN[BackupNo7Zip]="Backup requires 7-Zip. Install 7-Zip 22.00+ and retry."

MSG_EN[PartBackupMenu]="Backup critical partitions (nvram/persist/modemst)"
MSG_EN[PartBackupTitle]="BACKUP CRITICAL PARTITIONS"
MSG_EN[PartBackupInfo]="Reads nvram, persist, modemst1/2, fsg, fsc, misc, bluetooth, oem via dd + gzip."
MSG_EN[PartBackupRootWarn]="Root is required (adb shell id must return uid=0). Use recovery with adb root."
MSG_EN[PartBackupNoRoot]="ERROR: root required. Cannot read raw partitions."
MSG_EN[PartBackupNoPart]="Partition not found, skipping: %s"
MSG_EN[PartBackupProgress]="Reading %s"
MSG_EN[PartBackupDone]="Backup OK: %s partition(s) -> %s"
MSG_EN[PartBackupFailed]="Backup FAILED: %s"

MSG_EN[SideloadMenu]="Flash recovery ZIP (.zip) via ADB Sideload"
MSG_EN[SideloadTitle]="ADB SIDELOAD"
MSG_EN[SideloadSelect]="Select recovery ZIP:"
MSG_EN[SideloadReady]="Press Enter to start sideload, or type 'reboot' to reboot to sideload mode:"
MSG_EN[SideloadReboot]="Rebooting to sideload mode..."
MSG_EN[SideloadManual]="Ensure recovery is in ADB Sideload mode."
MSG_EN[Sideloading]="Sideloading %s..."
MSG_EN[SideloadDone]="Sideload OK: %s"
MSG_EN[SideloadFailed]="Sideload FAILED: %s"
MSG_EN[SideloadAnother]="Flash another ZIP? (y/N): "
MSG_EN[ExitCodeMsg]="Exit code: %s"

MSG_RU[MainMenuTitle]="GSI Flash Tool"
MSG_RU[LogFile]="Лог"
MSG_RU[MenuCheckDev]="Проверить устройства (ADB / Fastboot)"
MSG_RU[MenuFromAndroid]="Android  -> Fastbootd"
MSG_RU[MenuFromRecovery]="Recovery -> Fastbootd"
MSG_RU[MenuFromBoot]="Bootloader -> Fastbootd"
MSG_RU[MenuAlreadyFb]="Уже в Fastbootd"
MSG_RU[ServiceMenu]="СЕРВИСНОЕ МЕНЮ"
MSG_RU[Exit]="Выход"
MSG_RU[Input]="Ввод: "
MSG_RU[Back]="Назад"
MSG_RU[ActiveSlotLine]="Активный слот: %s  [A/B: %s]"

MSG_RU[ActionUpdate]="Обновить систему"
MSG_RU[ActionReset]="Сброс и прошивка (Full Wipe)"
MSG_RU[ActionSlot]="Прошить в указанный слот (A/B)"
MSG_RU[ActionSwitch]="Переключить активный слот"
MSG_RU[ActionDirty]="Грязная прошивка"

MSG_RU[Backing]="Бэкап /data через ADB-стрим"
MSG_RU[FlashingGki]="Прошивка GKI-ядер (boot + vendor_boot)"
MSG_RU[EmergencyFix]="Экстренный откат (оба слота)"

MSG_RU[CheckingBl]="Проверка загрузчика..."
MSG_RU[BlUnlocked]="Загрузчик: РАЗБЛОКИРОВАН"
MSG_RU[BlLocked]="КРИТИЧЕСКАЯ ОШИБКА: Загрузчик заблокирован!"
MSG_RU[BlOemDisabled]="ОШИБКА: в Android выключен OEM Unlock!"

MSG_RU[WaitAdb]="Ожидание ADB-устройства"
MSG_RU[WaitFastboot]="Ожидание Fastboot-устройства"
MSG_RU[Timeout]="[ТАЙМ-АУТ]"
MSG_RU[Ok]="[OK]"

MSG_RU[Error]="ОШИБКА"
MSG_RU[Warning]="ВНИМАНИЕ"
MSG_RU[Cancel]="Отменено."
MSG_RU[InvalidChoice]="Неверный ввод."
MSG_RU[PressKey]="Нажмите Enter для продолжения..."
MSG_RU[EnterConfirm]="Выполнить? (y/N): "
MSG_RU[EnterSlot]="Слот (a/b): "
MSG_RU[FlashOk]="Готово."

MSG_RU[ToolCheck]="Проверка версий утилит"
MSG_RU[ToolMissing]="не найден"
MSG_RU[VersionTooOld]="версия устарела (нужно >= %s)"
MSG_RU[VersionUnknown]="версия не определена"
MSG_RU[ToolsWarn]="Часть утилит отсутствует или устарела. Базовые операции могут не работать."
MSG_RU[StrictFail]="Включён строгий режим проверки: отказ из-за проблем с версиями."

MSG_RU[FoundImg]="Найден образ системы"
MSG_RU[NoSystemImg]="Образы системы не найдены."
MSG_RU[ChooseImg]="Найдено несколько образов. Выберите"
MSG_RU[ImgSuspect1]="ВНИМАНИЕ: один или несколько образов подозрительно малы (<100 МБ)."
MSG_RU[ImgSuspect2]="         Типичный GSI весит 600 МБ - 4 ГБ. Файл может быть повреждён,"
MSG_RU[ImgSuspect3]="         недокачан, или это вовсе не образ системы."
MSG_RU[ContinueAnyway]="Всё равно продолжить? (y/N): "

MSG_RU[Unpacking]="Распаковка: %s -> %s"
MSG_RU[UnpackFailed]="Ошибка распаковки: %s"
MSG_RU[UnpackProgress]="распаковка"
MSG_RU[Need7Zip]="Для %s нужен 7-Zip"

MSG_RU[RebuildSuper]="РЕКОНСТРУКЦИЯ SUPER"
MSG_RU[RebootToFb]="Перезагрузка в Fastbootd..."
MSG_RU[NotInFbReboot]="Не в Fastbootd, нужна перезагрузка"
MSG_RU[TargetPart]="Целевой раздел: %s"
MSG_RU[NewSize]="Новый размер: %s байт"
MSG_RU[NotTouching]="НЕ трогаем: vendor / odm / vendor_dlkm / system_dlkm"
MSG_RU[SuperBigWarn]="ВНИМАНИЕ: раздел > 4 ГБ. Возможно переполнение на MTK."
MSG_RU[CreateFailed]="КРИТИЧНО: create-logical-partition не удалось."
MSG_RU[CreateFailed2]="super остался без system/product/system_ext. НЕ ПЕРЕЗАГРУЖАЙТЕ."

MSG_RU[ShaHeader]="ПРОВЕРКА SHA256:"
MSG_RU[ShaFileFound]="[INFO] Найден файл .sha256."
MSG_RU[ShaPrompt]="Скопируйте SHA256 со страницы релиза и вставьте сюда (или Enter — пропустить)."
MSG_RU[ShaPromptShort]="Hash"
MSG_RU[ShaOk]="[SHA256] OK."
MSG_RU[ShaSkipNoHash]="[SHA256] Хеш не распознан. Пропуск."
MSG_RU[ShaSkipTooBig]="[SHA256] Файл .sha256 слишком большой. Пропуск."
MSG_RU[ShaSkipErr]="[SHA256] Ошибка вычисления хеша. Пропуск."
MSG_RU[ShaSkipUser]="[SHA256] Проверка пропущена пользователем."
MSG_RU[ShaMismatch]="Несовпадение SHA256! Реальный: %s"
MSG_RU[ShaRiskPrompt]="Продолжить на свой риск? (y/N): "

MSG_RU[VbMissing]="ВНИМАНИЕ: vbmeta.img не найден. Возможен bootloop."
MSG_RU[VbContinueNo]="Продолжить без vbmeta? (y/N): "
MSG_RU[VbInUserspace]="ВНИМАНИЕ: вы в Fastbootd. vbmeta — физический раздел."
MSG_RU[VbFlashing]="Прошивка vbmeta..."

MSG_RU[NotAb]="Устройство не A/B."
MSG_RU[SetActiveWarn]="ВНИМАНИЕ: вы в Fastbootd. set_active может не работать на MTK."
MSG_RU[SetActiveTry]="Всё равно попробовать? (y/N): "
MSG_RU[CurrentSlotMsg]="Текущий слот: %s"
MSG_RU[SetActiveFail]="ОШИБКА: set_active не удалось. На MTK используйте bootloader, не fastbootd."

MSG_RU[SelectBoot]="Выберите BOOT (ядро):"
MSG_RU[SelectVendor]="Выберите VENDOR_BOOT:"
MSG_RU[SelectStableBoot]="Стабильный BOOT-образ:"
MSG_RU[SelectStableVb]="Стабильный VENDOR_BOOT-образ:"
MSG_RU[FlashToSlot]="Прошить в слот _%s? (y/N): "

MSG_RU[BackupTitle]="БЭКАП /DATA ЧЕРЕЗ ADB-СТРИМ"
MSG_RU[BackupWarning]="Убедитесь, что телефон в recovery (например, OrangeFox) и /data расшифрована."
MSG_RU[BackupCriticalWarn]="ВНИМАНИЕ: бэкап /data НЕ включает IMEI, MAC Wi-Fi/Bluetooth и ключи Widevine."
MSG_RU[BackupCriticalHint]="         Они лежат в /persist, /nvram, /modemst*, /misc. Бэкапьте их отдельно из recovery."
MSG_RU[BackupMountOk]="Вывод проверки mount записан в лог."
MSG_RU[BackupMountAsk]="/data смонтирована и расшифрована? (y/N): "
MSG_RU[BackupNoExcl]="tar не поддерживает --exclude, делаем полный бэкап"
MSG_RU[BackupProgress]="Бэкап /data"
MSG_RU[BackupDone]="Бэкап готов: %s"
MSG_RU[BackupFailed]="Бэкап НЕ УДАЛСЯ. См. лог:"
MSG_RU[BackupNo7Zip]="Для бэкапа нужен 7-Zip. Установите 7-Zip 22.00+ и повторите."

MSG_RU[PartBackupMenu]="Бэкап критических разделов (nvram/persist/modemst)"
MSG_RU[PartBackupTitle]="БЭКАП КРИТИЧЕСКИХ РАЗДЕЛОВ"
MSG_RU[PartBackupInfo]="Читает nvram, persist, modemst1/2, fsg, fsc, misc, bluetooth, oem через dd + gzip."
MSG_RU[PartBackupRootWarn]="Нужен root (adb shell id должен вернуть uid=0). Используйте recovery с adb root."
MSG_RU[PartBackupNoRoot]="ОШИБКА: нужен root. Невозможно прочитать raw-разделы."
MSG_RU[PartBackupNoPart]="Раздел не найден, пропуск: %s"
MSG_RU[PartBackupProgress]="Чтение %s"
MSG_RU[PartBackupDone]="Бэкап готов: %s разделов -> %s"
MSG_RU[PartBackupFailed]="Бэкап НЕ УДАЛСЯ: %s"

MSG_RU[SideloadMenu]="Прошивка recovery-архива (.zip) через ADB Sideload"
MSG_RU[SideloadTitle]="ADB SIDELOAD"
MSG_RU[SideloadSelect]="Выберите recovery-архив:"
MSG_RU[SideloadReady]="Нажмите Enter для начала прошивки, или введите 'reboot' для перезагрузки в режим sideload:"
MSG_RU[SideloadReboot]="Перезагрузка в режим sideload..."
MSG_RU[SideloadManual]="Убедитесь, что рекавери в режиме ADB Sideload."
MSG_RU[Sideloading]="Прошивка %s..."
MSG_RU[SideloadDone]="Sideload OK: %s"
MSG_RU[SideloadFailed]="Sideload FAILED: %s"
MSG_RU[SideloadAnother]="Прошить ещё один ZIP? (y/N): "
MSG_RU[ExitCodeMsg]="Код выхода: %s"

if [ -n "$FORCE_LANG" ]; then
    LANG_CODE="$FORCE_LANG"
elif [[ "${LANG:-}" =~ ^ru ]] || [[ "${LC_ALL:-}" =~ ^ru ]] || [[ "${LC_MESSAGES:-}" =~ ^ru ]]; then
    LANG_CODE="ru"
fi

t() {
    local key="$1"
    if [ "$LANG_CODE" = "ru" ]; then
        echo "${MSG_RU[$key]:-${MSG_EN[$key]:-$key}}"
    else
        echo "${MSG_EN[$key]:-$key}"
    fi
}

tf() {
    local key="$1"; shift
    local fmt
    fmt="$(t "$key")"
    printf "$fmt" "$@"
}

# ==============================================================================
# Logging — stderr for live output, file for archive
# ==============================================================================
LOG_DIR="$SCRIPT_DIR/logs"; mkdir -p "$LOG_DIR"
LOG="$LOG_DIR/gsi-tool_${TOOL_VERSION}_$(date +%Y%m%d_%H%M%S).log"
{
    echo "=== SESSION START $(date) ==="
    echo "Version: $TOOL_VERSION"
    echo "Build:   $BUILD"
    echo "Arch: $ARCH"
    echo "Lang: $LANG_CODE (LANG=${LANG:-unset})"
    echo "StrictVersions: $STRICT_VERSIONS"
    echo "Serial: ${SERIAL:-(auto)}"
    echo "PWD: $PWD"
} >> "$LOG"

MSG_EN[UserBackupMenu]="Backup apps, settings & /sdcard (ADB + root)"
MSG_EN[UserRecoverMenu]="Restore apps, settings & /sdcard (ADB + root)"
MSG_RU[UserBackupMenu]="Бэкап приложений, настроек и /sdcard (ADB + root)"
MSG_RU[UserRecoverMenu]="Восстановление приложений, настроек и /sdcard (ADB + root)"

MSG_EN[MenuCheckDev]="Check & Device Info (ADB / Fastboot / Slots)"
MSG_EN[MenuBackup]="Backup & Restore (apps, /data, partitions)"
MSG_EN[MenuFlash]="Flash GSI & manage A/B slots"
MSG_EN[MenuService]="Service & Emergency recovery (GKI, slots, Sideload)"
MSG_EN[FlashEntryTitle]="SELECT DEVICE STATE FOR FLASHING"
MSG_RU[MenuCheckDev]="Проверка и информация об устройстве (ADB / Fastboot / слоты)"
MSG_RU[MenuBackup]="Бэкап и восстановление (приложения, данные, /data, разделы)"
MSG_RU[MenuFlash]="Прошивка GSI и управление слотами A/B"
MSG_RU[MenuService]="Сервис и аварийное восстановление (ядра GKI, слоты, Sideload)"
MSG_RU[FlashEntryTitle]="ВЫБЕРИТЕ ТЕКУЩИЙ РЕЖИМ УСТРОЙСТВА"
MSG_EN[UbNoAdb]="No ADB connection or user apps."
MSG_EN[UbNoRoot]="ERROR: Root su required."
MSG_EN[UbHead]="User applications: %d\n"
MSG_EN[UbFound]="Extra: [S]ettings [W]iFi [C]ontacts/Calls/SMS [M]odules [F]olders"
MSG_EN[UbExit]="  0) Exit"
MSG_EN[UbPrompt]="Select (1 4, 10-12, all -5, S W C M F, 0=exit): "
MSG_EN[UbBye]="Exit."
MSG_EN[UbBad]="[!] Invalid input. Try again."
MSG_EN[UbSel]="Selected: %d apps, extras: %s\n"
MSG_EN[UbBkApp]="[%s] >>> App (%d/%d): %s\n"
MSG_EN[UbBkSet]="[%s] >>> Backing up system settings...\n"
MSG_EN[UbBkWifi]="[%s] >>> Backing up Wi-Fi networks...\n"
MSG_EN[UbBkCall]="[%s] >>> Backing up Contacts, CallLog & SMS...\n"
MSG_EN[UbBkMod]="[%s] >>> Backing up /data/adb/modules...\n"
MSG_EN[UbBkFld]="[%s] >>> Backing up /sdcard/%s...\n"
MSG_EN[UbFldHead]="Select /sdcard folders (e.g. 1 2, all, 0=skip): "
MSG_EN[UbDone]="[%s] Done! Saved to: %s (elapsed: %s)\n"
MSG_EN[UbStats]="Raw size: %s -> Compressed: %s (saved: %s)\n"
MSG_EN[UrNoDirs]="No backup_* folders found."
MSG_EN[UrSelDir]="Backup folder: %s\n"
MSG_EN[UrMultiDir]="Select backup folder:"
MSG_EN[UrPDir]="Folder number (Enter=latest [%d], 0=exit): "
MSG_EN[UrItems]="Items in %s: %d\n"
MSG_EN[UrPItem]="Select (1 3, 5-8, all -2, 0=exit): "
MSG_EN[UrRest]="[%s] >>> Restoring (%d/%d): %s\n"
MSG_EN[UrDone]="[%s] Done! Restore completed (elapsed: %s)\n"

MSG_RU[UbNoAdb]="Нет ADB или пользовательских приложений."
MSG_RU[UbNoRoot]="ОШИБКА: Требуется root (su)."
MSG_RU[UbHead]="Пользовательских приложений: %d\n"
MSG_RU[UbFound]="Доп.: [S]Настройки [W]iFi [C]Контакты/Звонки/SMS [M]Модули [F]Папки"
MSG_RU[UbExit]="  0) Выход"
MSG_RU[UbPrompt]="Выбор (1 4, 10-12, all -5, S W C M F, 0=выход): "
MSG_RU[UbBye]="Выход."
MSG_RU[UbBad]="[!] Некорректный ввод. Повторите."
MSG_RU[UbSel]="Выбрано: %d прил., доп.: %s\n"
MSG_RU[UbBkApp]="[%s] >>> Приложение (%d/%d): %s\n"
MSG_RU[UbBkSet]="[%s] >>> Бэкап системных настроек...\n"
MSG_RU[UbBkWifi]="[%s] >>> Бэкап сетей Wi-Fi...\n"
MSG_RU[UbBkCall]="[%s] >>> Бэкап контактов, звонков и SMS...\n"
MSG_RU[UbBkMod]="[%s] >>> Бэкап модулей /data/adb/modules...\n"
MSG_RU[UbBkFld]="[%s] >>> Бэкап /sdcard/%s...\n"
MSG_RU[UbFldHead]="Выберите папки /sdcard (1 2, all, 0=пропустить): "
MSG_RU[UbDone]="[%s] Готово! Папка: %s (время: %s)\n"
MSG_RU[UbStats]="Исходный размер: %s -> Сжатый: %s (сэкономлено: %s)\n"
MSG_RU[UrNoDirs]="Папки backup_* не найдены."
MSG_RU[UrSelDir]="Папка бэкапа: %s\n"
MSG_RU[UrMultiDir]="Выберите папку бэкапа:"
MSG_RU[UrPDir]="Номер папки (Enter=последняя [%d], 0=выход): "
MSG_RU[UrItems]="Элементы в %s: %d\n"
MSG_RU[UrPItem]="Выбор (1 3, 5-8, all -2, 0=выход): "
MSG_RU[UrRest]="[%s] >>> Восстановление (%d/%d): %s\n"
MSG_RU[UrDone]="[%s] Готово! Восстановление завершено (время: %s)\n"
