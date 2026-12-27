#!/usr/bin/env bash
FORCE_LANG=""; SERIAL=""
while [ $# -gt 0 ]; do
    case "$1" in
        -Lang|--lang) FORCE_LANG="$2"; shift 2 ;;
        --lang=*|-Lang=*) FORCE_LANG="${1#*=}"; shift ;;
        -Serial|--serial) SERIAL="$2"; shift 2 ;;
        --serial=*|-Serial=*) SERIAL="${1#*=}"; shift ;;
        -Help|--help|-h) echo "Usage: $0 [-Lang ru|en] [-Serial <id>]"; exit 0 ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done

LANG_CODE="en"
if [ -n "$FORCE_LANG" ]; then LANG_CODE="$FORCE_LANG"
elif [[ "${LANG:-}${LC_ALL:-}${LC_MESSAGES:-}" =~ ru ]]; then LANG_CODE="ru"; fi

declare -A M_EN M_RU
M_EN=([NoAdb]="No ADB connection or user apps." [NoRoot]="ERROR: Root 'su' required." [Head]="User applications: %d\n" [Found]="Extra: [S]ettings [W]iFi [C]ontacts/Calls/SMS [M]odules [F]olders" [Exit]="  0) Exit" [Prompt]="Select (1 4, 10-12, all -5, S W C M F, 0=exit): " [Bye]="Exit." [Bad]="[!] Invalid input. Try again." [Sel]="Selected: %d apps, extras: %s\n" [BkApp]="[%s] >>> App (%d/%d): %s\n" [BkSet]="[%s] >>> Backing up system settings...\n" [BkWifi]="[%s] >>> Backing up Wi-Fi networks...\n" [BkCall]="[%s] >>> Backing up Contacts, CallLog & SMS...\n" [BkMod]="[%s] >>> Backing up /data/adb/modules...\n" [BkFld]="[%s] >>> Backing up /sdcard/%s...\n" [FldHead]="Select /sdcard folders (e.g. 1 2, all, 0=skip): " [Done]="[%s] Done! Saved to: %s (elapsed: %s)\n" [Stats]="Raw size: %s -> Compressed: %s (saved: %s)\n")
M_RU=([NoAdb]="Нет ADB или пользовательских приложений." [NoRoot]="ОШИБКА: Требуется root ('su')." [Head]="Пользовательских приложений: %d\n" [Found]="Доп.: [S]Настройки [W]iFi [C]Контакты/Звонки/SMS [M]Модули [F]Папки" [Exit]="  0) Выход" [Prompt]="Выбор (1 4, 10-12, all -5, S W C M F, 0=выход): " [Bye]="Выход." [Bad]="[!] Некорректный ввод. Повторите." [Sel]="Выбрано: %d прил., доп.: %s\n" [BkApp]="[%s] >>> Приложение (%d/%d): %s\n" [BkSet]="[%s] >>> Бэкап системных настроек...\n" [BkWifi]="[%s] >>> Бэкап сетей Wi-Fi...\n" [BkCall]="[%s] >>> Бэкап контактов, звонков и SMS...\n" [BkMod]="[%s] >>> Бэкап модулей /data/adb/modules...\n" [BkFld]="[%s] >>> Бэкап /sdcard/%s...\n" [FldHead]="Выберите папки /sdcard (1 2, all, 0=пропустить): " [Done]="[%s] Готово! Папка: %s (время: %s)\n" [Stats]="Исходный размер: %s -> Сжатый: %s (сэкономлено: %s)\n")

t() { [ "$LANG_CODE" = "ru" ] && echo "${M_RU[$1]:-${M_EN[$1]}}" || echo "${M_EN[$1]}"; }
tf() { local k="$1"; shift; printf "$(t "$k")" "$@"; }
adb_c() { [ -n "$SERIAL" ] && adb -s "$SERIAL" "$@" || adb "$@"; }
fmt_dur() { printf "%dm %02ds" $(($1/60)) $(($1%60)); }
fmt_sz() { numfmt --to=iec-i --suffix=B "$1" 2>/dev/null || echo "${1} B"; }

bdir="backup_$(date +%Y-%m-%d_%H-%M)"
mkdir -p "$bdir"

stream_zst() {
    local out_file="$1"
    tee >(zstd -T0 -6 -o "$out_file") | wc -c >> "$bdir/.raw_bytes"
}

# wait for adb (up to 15 s)
w=0
while [ $w -lt 15 ]; do
    st=$(adb_c get-state 2>/dev/null || true)
    [ "$st" = "device" ] && break
    sleep 1; w=$((w+1))
done
[ "$st" != "device" ] && { rmdir "$bdir" 2>/dev/null || true; t NoAdb; exit 1; }

mapfile -t pkgs < <(adb_c shell pm list packages -3 2>/dev/null | tr -d '\r' | sed 's/^package://;/^$/d' | sort)
total=${#pkgs[@]}
[ "$total" -eq 0 ] && { rmdir "$bdir" 2>/dev/null || true; t NoAdb; exit 1; }
[[ "$(adb_c shell "su -c id" 2>/dev/null)" != *"uid=0"* ]] && { t NoRoot >&2; exit 1; }

tf Head "$total"
echo "------------------------------------------------------------"
t Exit
for i in "${!pkgs[@]}"; do printf "%3d) %s\n" "$((i+1))" "${pkgs[$i]}"; done
echo "------------------------------------------------------------"
t Found

while true; do
    read -rp "$(t Prompt)" choice
    choice=$(echo "$choice" | xargs)
    [ "$choice" = "0" ] && { rmdir "$bdir" 2>/dev/null || true; t Bye; exit 0; }
    [ -z "$choice" ] && { t Bad; continue; }

    declare -A inc=() exc=()
    do_s=0; do_w=0; do_c=0; do_m=0; do_f=0; ok=1
    for tok in ${choice//,/ }; do
        case "${tok^^}" in
            ALL|ВСЕ|A|\*) for ((i=1;i<=total;i++)); do inc[$i]=1; done ;;
            S) do_s=1 ;; W) do_w=1 ;; C) do_c=1 ;; M) do_m=1 ;; F) do_f=1 ;;
            *)
                if [[ "$tok" =~ ^-([0-9]+)-([0-9]+)$ ]] && [ "${BASH_REMATCH[1]}" -le "${BASH_REMATCH[2]}" ]; then
                    for ((i=${BASH_REMATCH[1]};i<=${BASH_REMATCH[2]};i++)); do exc[$i]=1; done
                elif [[ "$tok" =~ ^-([0-9]+)$ ]]; then exc[${BASH_REMATCH[1]}]=1
                elif [[ "$tok" =~ ^([0-9]+)-([0-9]+)$ ]] && [ "${BASH_REMATCH[1]}" -le "${BASH_REMATCH[2]}" ]; then
                    for ((i=${BASH_REMATCH[1]};i<=${BASH_REMATCH[2]};i++)); do [ "$i" -ge 1 ] && [ "$i" -le "$total" ] && inc[$i]=1; done
                elif [[ "$tok" =~ ^[0-9]+$ ]] && [ "$tok" -ge 1 ] && [ "$tok" -le "$total" ]; then inc[$tok]=1
                else ok=0; fi ;;
        esac
    done
    sel_pkgs=()
    if [ "$ok" -eq 1 ]; then
        for ((i=1;i<=total;i++)); do [ -n "${inc[$i]:-}" ] && [ -z "${exc[$i]:-}" ] && sel_pkgs+=("${pkgs[$((i-1))]}"); done
    fi
    unset inc exc
    if [ "$ok" -eq 1 ] && { [ "${#sel_pkgs[@]}" -gt 0 ] || [ $((do_s+do_w+do_c+do_m+do_f)) -gt 0 ]; }; then break; fi
    t Bad
done

sel_folders=()
if [ "$do_f" -eq 1 ]; then
    mapfile -t sd_dirs < <(adb_c shell "su -c 'ls -1 /sdcard'" 2>/dev/null | tr -d '\r' | grep -vxE 'Android|Backups|lost\+found|\.thumbnails|\..*' | sort)
    if [ "${#sd_dirs[@]}" -gt 0 ]; then
        for i in "${!sd_dirs[@]}"; do printf "  %2d) /sdcard/%s\n" "$((i+1))" "${sd_dirs[$i]}"; done
        read -rp "$(t FldHead)" f_ch
        for tok in ${f_ch//,/ }; do
            if [[ "${tok^^}" =~ ^(ALL|ВСЕ)$ ]]; then sel_folders=("${sd_dirs[@]}"); break
            elif [[ "$tok" =~ ^[0-9]+$ ]] && [ "$tok" -ge 1 ] && [ "$tok" -le "${#sd_dirs[@]}" ]; then sel_folders+=("${sd_dirs[$((tok-1))]}"); fi
        done
    fi
fi

extras=""; [ $do_s -eq 1 ] && extras+="S "; [ $do_w -eq 1 ] && extras+="W "; [ $do_c -eq 1 ] && extras+="C "; [ $do_m -eq 1 ] && extras+="M "; [ "${#sel_folders[@]}" -gt 0 ] && extras+="F(${#sel_folders[@]})"
tf Sel "${#sel_pkgs[@]}" "${extras:-none}"

SECONDS=0; raw_bytes=0

cur=0
for pkg in "${sel_pkgs[@]}"; do
    cur=$((cur+1))
    tf BkApp "$(date +%H:%M:%S)" "$cur" "${#sel_pkgs[@]}" "$pkg"
    apk_dir=$(dirname "$(adb_c shell pm path "$pkg" | tr -d '\r' | head -n1 | sed 's/^package://')")

    adb_c exec-out "su -c 'tar -cf - -C \"$apk_dir\" . --transform=\"s,^\.,apk,\" 2>/dev/null'" | stream_zst "$bdir/$pkg.apk.tar.zst"
    adb_c exec-out "su -c 'tar -cf - --exclude=\"$pkg/cache\" --exclude=\"$pkg/code_cache\" -C /data/data \"$pkg\" 2>/dev/null'" | stream_zst "$bdir/$pkg.data.tar.zst"
    if [ "$(adb_c shell "[ -d \"/sdcard/Android/data/$pkg\" ] && echo Y" | tr -d '\r')" = "Y" ]; then
        adb_c exec-out "su -c 'tar -cf - -C /sdcard/Android/data \"$pkg\" 2>/dev/null'" | stream_zst "$bdir/$pkg.extdata.tar.zst"
    fi
done

if [ "$do_s" -eq 1 ]; then
    tf BkSet "$(date +%H:%M:%S)"
    for ns in system secure global; do adb_c shell "settings list $ns" | tr -d '\r' | sed "s/^/$ns:/"; done > "$bdir/_android_settings.txt"
    raw_bytes=$((raw_bytes + $(stat -c%s "$bdir/_android_settings.txt" 2>/dev/null || echo 0)))
fi

if [ "$do_w" -eq 1 ]; then
    tf BkWifi "$(date +%H:%M:%S)"
    adb_c shell "su -c 'cat /data/misc/apexdata/com.android.wifi/WifiConfigStore.xml 2>/dev/null || cat /data/misc/wifi/WifiConfigStore.xml 2>/dev/null'" > "$bdir/_wifi_store.xml"
    if [ -s "$bdir/_wifi_store.xml" ]; then
        raw_bytes=$((raw_bytes + $(stat -c%s "$bdir/_wifi_store.xml" 2>/dev/null || echo 0)))
    else
        rm -f "$bdir/_wifi_store.xml"
    fi
fi

if [ "$do_c" -eq 1 ]; then
    tf BkCall "$(date +%H:%M:%S)"
    adb_c shell "su -c 'content query --uri content://com.android.contacts/data --projection raw_contact_id:mimetype:data1:data2'" | tr -d '\r' > "$bdir/_contacts.raw"
    adb_c shell "su -c 'content query --uri content://call_log/calls --projection number:date:duration:type:name'" | tr -d '\r' > "$bdir/_calls.raw"
    adb_c shell "su -c 'content query --uri content://sms --projection address:date:type:body:read'" | tr -d '\r' > "$bdir/_sms.raw"
    raw_bytes=$((raw_bytes + $(stat -c%s "$bdir/_contacts.raw" 2>/dev/null || echo 0) + $(stat -c%s "$bdir/_calls.raw" 2>/dev/null || echo 0) + $(stat -c%s "$bdir/_sms.raw" 2>/dev/null || echo 0)))
fi

if [ "$do_m" -eq 1 ]; then
    tf BkMod "$(date +%H:%M:%S)"
    if [ "$(adb_c shell "su -c '[ -d /data/adb/modules ] && echo Y'" | tr -d '\r')" = "Y" ]; then
        adb_c exec-out "su -c 'tar -cf - -C /data/adb modules 2>/dev/null'" | stream_zst "$bdir/_adb_modules.tar.zst"
    fi
fi

for fld in "${sel_folders[@]}"; do
    tf BkFld "$(date +%H:%M:%S)" "$fld"
    adb_c exec-out "su -c 'tar -cf - --exclude=\"*/.thumbnails\" -C /sdcard \"$fld\" 2>/dev/null'" | stream_zst "$bdir/_sdcard_${fld}.tar.zst"
done

if [ -f "$bdir/.raw_bytes" ]; then
    pipe_bytes=$(awk '{s+=$1} END {print s+0}' "$bdir/.raw_bytes")
    raw_bytes=$((raw_bytes + pipe_bytes))
    rm -f "$bdir/.raw_bytes"
fi

comp_bytes=$(du -sb "$bdir" | awk '{print $1}')
saved_bytes=$((raw_bytes > comp_bytes ? raw_bytes - comp_bytes : 0))
echo "------------------------------------------------------------"
tf Done "$(date +%H:%M:%S)" "$bdir" "$(fmt_dur "$SECONDS")"
tf Stats "$(fmt_sz "$raw_bytes")" "$(fmt_sz "$comp_bytes")" "$(fmt_sz "$saved_bytes")"
