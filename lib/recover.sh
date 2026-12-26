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
M_EN=([NoDirs]="No backup_* folders found." [SelDir]="Backup folder: %s\n" [MultiDir]="Select backup folder:" [Exit]="  0) Exit" [PDir]="Folder number (Enter=latest [%d], 0=exit): " [Bad]="[!] Invalid input. Try again." [Items]="Items in %s: %d\n" [PItem]="Select (1 3, 5-8, all -2, 0=exit): " [Bye]="Exit." [NoRoot]="ERROR: Root 'su' required." [Rest]="[%s] >>> Restoring (%d/%d): %s\n" [Done]="[%s] Done! Restore completed (elapsed: %s)\n")
M_RU=([NoDirs]="Папки backup_* не найдены." [SelDir]="Папка бэкапа: %s\n" [MultiDir]="Выберите папку бэкапа:" [Exit]="  0) Выход" [PDir]="Номер папки (Enter=последняя [%d], 0=выход): " [Bad]="[!] Некорректный ввод. Повторите." [Items]="Элементы в %s: %d\n" [PItem]="Выбор (1 3, 5-8, all -2, 0=выход): " [Bye]="Выход." [NoRoot]="ОШИБКА: Требуется root ('su')." [Rest]="[%s] >>> Восстановление (%d/%d): %s\n" [Done]="[%s] Готово! Восстановление завершено (время: %s)\n")

t() { [ "$LANG_CODE" = "ru" ] && echo "${M_RU[$1]:-${M_EN[$1]}}" || echo "${M_EN[$1]}"; }
tf() { local k="$1"; shift; printf "$(t "$k")" "$@"; }
adb_c() { [ -n "$SERIAL" ] && adb -s "$SERIAL" "$@" || adb "$@"; }
fmt_dur() { printf "%dm %02ds" $(($1/60)) $(($1%60)); }

mapfile -t dirs < <(find . -maxdepth 1 -type d -name "backup_*" | sed 's|^\./||' | sort)
[ "${#dirs[@]}" -eq 0 ] && { t NoDirs; exit 1; }
if [ "${#dirs[@]}" -eq 1 ]; then bdir="${dirs[0]}"; tf SelDir "$bdir"
else
    t MultiDir; t Exit
    for i in "${!dirs[@]}"; do printf "%3d) %s\n" "$((i+1))" "${dirs[$i]}"; done
    while true; do
        read -rp "$(tf PDir "${#dirs[@]}")" d_idx; d_idx=$(echo "$d_idx" | xargs)
        [ "$d_idx" = "0" ] && { t Bye; exit 0; }
        [ -z "$d_idx" ] && { bdir="${dirs[-1]}"; break; }
        [[ "$d_idx" =~ ^[0-9]+$ ]] && [ "$d_idx" -ge 1 ] && [ "$d_idx" -le "${#dirs[@]}" ] && { bdir="${dirs[$((d_idx-1))]}"; break; }
        t Bad
    done
fi

items=(); types=()
shopt -s nullglob
for f in "$bdir"/*.apk.tar.zst; do items+=("$(basename "$f" .apk.tar.zst)"); types+=("app"); done
[ -f "$bdir/_android_settings.txt" ] && { items+=("[System Settings]"); types+=("set"); }
[ -f "$bdir/_wifi_store.xml" ] && { items+=("[Wi-Fi Networks]"); types+=("wifi"); }
{ [ -f "$bdir/_contacts.raw" ] || [ -f "$bdir/_calls.raw" ] || [ -f "$bdir/_sms.raw" ]; } && { items+=("[Contacts, CallLog & SMS]"); types+=("call"); }
[ -f "$bdir/_adb_modules.tar.zst" ] && { items+=("[Root Modules (/data/adb/modules)]"); types+=("mod"); }
for f in "$bdir"/_sdcard_*.tar.zst; do fn=$(basename "$f" .tar.zst); items+=("[/sdcard/${fn#_sdcard_}]"); types+=("fld:${fn#_sdcard_}"); done
shopt -u nullglob

total=${#items[@]}
[ "$total" -eq 0 ] && { t Bad; exit 1; }
echo "------------------------------------------------------------"
tf Items "$bdir" "$total"; t Exit
for i in "${!items[@]}"; do printf "%3d) %s\n" "$((i+1))" "${items[$i]}"; done
echo "------------------------------------------------------------"

while true; do
    read -rp "$(t PItem)" choice; choice=$(echo "$choice" | xargs)
    [ "$choice" = "0" ] && { t Bye; exit 0; }
    [ -z "$choice" ] && { t Bad; continue; }
    declare -A inc=() exc=(); ok=1
    for tok in ${choice//,/ }; do
        if [[ "${tok^^}" =~ ^(ALL|ВСЕ|A|\*)$ ]]; then for ((i=1;i<=total;i++)); do inc[$i]=1; done
        elif [[ "$tok" =~ ^-([0-9]+)-([0-9]+)$ ]] && [ "${BASH_REMATCH[1]}" -le "${BASH_REMATCH[2]}" ]; then
            for ((i=${BASH_REMATCH[1]};i<=${BASH_REMATCH[2]};i++)); do exc[$i]=1; done
        elif [[ "$tok" =~ ^-([0-9]+)$ ]]; then exc[${BASH_REMATCH[1]}]=1
        elif [[ "$tok" =~ ^([0-9]+)-([0-9]+)$ ]] && [ "${BASH_REMATCH[1]}" -le "${BASH_REMATCH[2]}" ]; then
            for ((i=${BASH_REMATCH[1]};i<=${BASH_REMATCH[2]};i++)); do [ "$i" -ge 1 ] && [ "$i" -le "$total" ] && inc[$i]=1; done
        elif [[ "$tok" =~ ^[0-9]+$ ]] && [ "$tok" -ge 1 ] && [ "$tok" -le "$total" ]; then inc[$tok]=1
        else ok=0; fi
    done
    sel_idx=()
    if [ "$ok" -eq 1 ]; then
        for ((i=1;i<=total;i++)); do [ -n "${inc[$i]:-}" ] && [ -z "${exc[$i]:-}" ] && sel_idx+=("$((i-1))"); done
    fi
    unset inc exc
    [ "$ok" -eq 1 ] && [ "${#sel_idx[@]}" -gt 0 ] && break
    t Bad
done

[[ "$(adb_c shell "su -c id" 2>/dev/null)" != *"uid=0"* ]] && { t NoRoot >&2; exit 1; }
SECONDS=0; cur=0
for idx in "${sel_idx[@]}"; do
    cur=$((cur+1)); name="${items[$idx]}"; tp="${types[$idx]}"
    tf Rest "$(date +%H:%M:%S)" "$cur" "${#sel_idx[@]}" "$name"
    case "$tp" in
        app)
            tmp=$(mktemp -d); zstd -dc "$bdir/$name.apk.tar.zst" | tar -xf - -C "$tmp"
            mapfile -t apks < <(find "$tmp" -name "*.apk")
            if [ "${#apks[@]}" -gt 0 ]; then
                adb_c install-multiple -g "${apks[@]}"
                perms=$(adb_c shell "dumpsys package $name" 2>/dev/null | tr -d '\r')
                for op in MANAGE_EXTERNAL_STORAGE SYSTEM_ALERT_WINDOW WRITE_SETTINGS REQUEST_INSTALL_PACKAGES; do
                    [[ "$perms" == *"$op"* ]] && adb_c shell "su -c 'appops set $name $op allow'" >/dev/null 2>&1
                done
            fi
            rm -rf "$tmp"
            if [ -f "$bdir/$name.data.tar.zst" ]; then
                adb_c shell am force-stop "$name" >/dev/null 2>&1
                uid=$(adb_c shell "dumpsys package $name | grep -E 'appId=|userId=' | head -n1" | tr -d '\r' | sed -E 's/.*(appId|userId)=([0-9]+).*/\2/' | tr -d '[:space:]')
                [ -z "$uid" ] && uid=$(adb_c shell "su -c 'stat -c %u /data/data/$name'" 2>/dev/null | tr -d '\r[:space:]')
                if [ -n "$uid" ]; then
                    tt=$(mktemp --suffix=.tar); zstd -dc "$bdir/$name.data.tar.zst" > "$tt"
                    adb_c push "$tt" /data/local/tmp/r_d.tar >/dev/null; rm -f "$tt"
                    adb_c shell "su -c 'rm -rf /data/data/$name/* && tar -xf /data/local/tmp/r_d.tar -C /data/data && chown -R $uid:$uid /data/data/$name && restorecon -RF /data/data/$name && rm -f /data/local/tmp/r_d.tar'"
                fi
            fi
            if [ -f "$bdir/$name.extdata.tar.zst" ]; then
                te=$(mktemp --suffix=.tar); zstd -dc "$bdir/$name.extdata.tar.zst" > "$te"
                adb_c push "$te" /data/local/tmp/r_e.tar >/dev/null; rm -f "$te"
                adb_c shell "su -c 'rm -rf /sdcard/Android/data/$name && tar -xf /data/local/tmp/r_e.tar -C /sdcard/Android/data && rm -f /data/local/tmp/r_e.tar'"
            fi ;;
        set)
            while IFS=: read -r ns k v; do
                [[ "$k" =~ ^(android_id|bluetooth_address|device_name|boot_count)$ ]] && continue
                adb_c shell "settings put $ns \"$k\" \"$v\"" 2>/dev/null
            done < "$bdir/_android_settings.txt" ;;
        wifi)
            adb_c push "$bdir/_wifi_store.xml" /data/local/tmp/w.xml >/dev/null
            adb_c shell "su -c 'cmd wifi set-wifi-enabled disabled; D=/data/misc/apexdata/com.android.wifi; [ ! -d \$D ] && D=/data/misc/wifi; cp /data/local/tmp/w.xml \$D/WifiConfigStore.xml && chown system:system \$D/WifiConfigStore.xml && chmod 600 \$D/WifiConfigStore.xml && restorecon \$D/WifiConfigStore.xml && rm -f /data/local/tmp/w.xml; cmd wifi set-wifi-enabled enabled'" ;;
        call)
            python3 -c '
import re, subprocess
ser = "'"$SERIAL"'"
base = ["adb", "-s", ser] if ser else ["adb"]
def run_su(cmd):
    return subprocess.run(base + ["shell", "su", "-c", cmd], capture_output=True, text=True).stdout
def ins(uri, fn, fields):
    try: txt = open(fn, encoding="utf-8", errors="ignore").read()
    except: return
    for row in txt.split("Row: ")[1:]:
        b = " ".join(f"--bind {k}:{t}:{repr(m.group(1))}" for k,t in fields if (m:=re.search(rf"{k}=(.*?)(?:, [a-z_]+=|$)", row, re.S)) and m.group(1)!="NULL")
        if b: run_su(f"content insert --uri {uri} {b}")
try:
    ctxt = open("'"$bdir"'/_contacts.raw", encoding="utf-8", errors="ignore").read()
    groups = {}
    for row in ctxt.split("Row: ")[1:]:
        m_id = re.search(r"raw_contact_id=([0-9]+)", row)
        m_mt = re.search(r"mimetype=([^,]+)", row)
        m_d1 = re.search(r"data1=(.*?)(?:, data2=|$)", row, re.S)
        m_d2 = re.search(r"data2=(.*)$", row, re.S)
        if m_id and m_mt and m_d1 and m_d1.group(1).strip() != "NULL":
            mt = m_mt.group(1).strip()
            if mt in ("vnd.android.cursor.item/name","vnd.android.cursor.item/phone_v2","vnd.android.cursor.item/email_v2","vnd.android.cursor.item/note"):
                groups.setdefault(m_id.group(1), []).append((mt, m_d1.group(1).strip(), m_d2.group(1).strip() if m_d2 else "NULL"))
    for items in groups.values():
        out = run_su("content insert --uri content://com.android.contacts/raw_contacts --bind account_type:s: --bind account_name:s:")
        m_new = re.search(r"/raw_contacts/([0-9]+)", out)
        if m_new:
            nid = m_new.group(1)
            for mt, d1, d2 in items:
                d2_arg = f"--bind data2:s:{repr(d2)}" if d2 != "NULL" else ""
                run_su(f"content insert --uri content://com.android.contacts/data --bind raw_contact_id:i:{nid} --bind mimetype:s:{mt} --bind data1:s:{repr(d1)} {d2_arg}")
except: pass
ins("content://call_log/calls", "'"$bdir"'/_calls.raw", [("number","s"),("date","l"),("duration","l"),("type","i"),("name","s")])
ins("content://sms", "'"$bdir"'/_sms.raw", [("address","s"),("date","l"),("type","i"),("body","s"),("read","i")])
' ;;
        mod)
            tm=$(mktemp --suffix=.tar); zstd -dc "$bdir/_adb_modules.tar.zst" > "$tm"
            adb_c push "$tm" /data/local/tmp/r_m.tar >/dev/null; rm -f "$tm"
            adb_c shell "su -c 'mkdir -p /data/adb/modules && tar -xf /data/local/tmp/r_m.tar -C /data/adb && chmod -R 755 /data/adb/modules/*/*.sh 2>/dev/null; restorecon -RF /data/adb/modules && rm -f /data/local/tmp/r_m.tar'" ;;
        fld:*)
            tfld=$(mktemp --suffix=.tar); zstd -dc "$bdir/_sdcard_${tp#fld:}.tar.zst" > "$tfld"
            adb_c push "$tfld" /data/local/tmp/r_f.tar >/dev/null; rm -f "$tfld"
            adb_c shell "su -c 'tar -xf /data/local/tmp/r_f.tar -C /sdcard && rm -f /data/local/tmp/r_f.tar'" ;;
    esac
done

echo "------------------------------------------------------------"
tf Done "$(date +%H:%M:%S)" "$(fmt_dur "$SECONDS")"
