# ==============================================================================
# lib/backup.sh — Interactive User Data & Apps Backup Module
# ==============================================================================

_ub_adb() { [ -n "$SERIAL" ] && adb -s "$SERIAL" "$@" || adb "$@"; }
_ub_dur() { printf "%dm %02ds" $(($1/60)) $(($1%60)); }
_ub_sz()  { numfmt --to=iec-i --suffix=B "$1" 2>/dev/null || echo "${1} B"; }

run_user_backup() {
    log "=== START run_user_backup ==="
    wait_for_adb || { t UbNoAdb; return 1; }
    local bdir="backup_$(date +%Y-%m-%d_%H-%M)"
    mkdir -p "$bdir"
    stream_zst() { tee >(zstd -T0 -6 -o "$1") | wc -c >> "$bdir/.raw_bytes"; }

    local pkgs total i choice tok a b n idx pkg pm_out apk_dir has_ext has_mod fld
    local do_s do_w do_c do_m do_f ok extras raw_bytes comp_bytes saved_bytes cur
    local -A inc exc; local -a sel_pkgs sd_dirs sel_folders
mapfile -t pkgs < <(_ub_adb shell pm list packages -3 2>/dev/null | tr -d '\r' | sed 's/^package://;/^$/d' | sort)
total=${#pkgs[@]}
[ "$total" -eq 0 ] && { rmdir "$bdir" 2>/dev/null || true; t UbNoAdb; return 1; }
[[ "$(_ub_adb shell "su -c id" 2>/dev/null)" != *"uid=0"* ]] && { t UbNoRoot >&2; return 1; }

tf UbHead "$total"
echo "------------------------------------------------------------"
t UbExit
for i in "${!pkgs[@]}"; do printf "%3d) %s\n" "$((i+1))" "${pkgs[$i]}"; done
echo "------------------------------------------------------------"
t UbFound

while true; do
    read -rp "$(t UbPrompt)" choice; read -ra _t <<< "$choice"; choice="${_t[*]}"
    [ "$choice" = "0" ] && { rmdir "$bdir" 2>/dev/null || true; t UbBye; return 0; }
    [ -z "$choice" ] && { t UbBad; continue; }

    declare -A inc=() exc=()
    do_s=0; do_w=0; do_c=0; do_m=0; do_f=0; ok=1
    for tok in ${choice//,/ }; do
        case "${tok^^}" in
            ALL|ВСЕ|A|"*") for ((i=1;i<=total;i++)); do inc[$i]=1; done ;;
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
    t UbBad
done

sel_folders=()
if [ "$do_f" -eq 1 ]; then
    mapfile -t sd_dirs < <(_ub_adb shell "su -c 'ls -1 /sdcard'" 2>/dev/null | tr -d '\r' | grep -vxE 'Android|Backups|lost\+found|\.thumbnails|\..*' | sort)
    if [ "${#sd_dirs[@]}" -gt 0 ]; then
        for i in "${!sd_dirs[@]}"; do printf "  %2d) /sdcard/%s\n" "$((i+1))" "${sd_dirs[$i]}"; done
        read -rp "$(t UbFldHead)" f_ch; read -ra _t <<< "$f_ch"; f_ch="${_t[*]}"
        for tok in ${f_ch//,/ }; do
            if [[ "${tok^^}" =~ ^(ALL|ВСЕ|A|*)$ ]]; then sel_folders=("${sd_dirs[@]}"); break
            elif [[ "$tok" =~ ^[0-9]+$ ]] && [ "$tok" -ge 1 ] && [ "$tok" -le "${#sd_dirs[@]}" ]; then sel_folders+=("${sd_dirs[$((tok-1))]}"); fi
        done
    fi
fi

extras=""; [ $do_s -eq 1 ] && extras+="S "; [ $do_w -eq 1 ] && extras+="W "; [ $do_c -eq 1 ] && extras+="C "; [ $do_m -eq 1 ] && extras+="M "; [ "${#sel_folders[@]}" -gt 0 ] && extras+="F(${#sel_folders[@]})"
tf UbSel "${#sel_pkgs[@]}" "${extras:-none}"

SECONDS=0; raw_bytes=0

cur=0
for pkg in "${sel_pkgs[@]}"; do
    cur=$((cur+1))
    tf UbBkApp "$(date +%H:%M:%S)" "$cur" "${#sel_pkgs[@]}" "$pkg"
    apk_dir=$(dirname "$(_ub_adb shell pm path "$pkg" | tr -d '\r' | head -n1 | sed 's/^package://')")

    _ub_adb exec-out "su -c 'tar -cf - -C \"$apk_dir\" . --transform=\"s,^\.,apk,\" 2>/dev/null'" | stream_zst "$bdir/$pkg.apk.tar.zst"
    _ub_adb exec-out "su -c 'tar -cf - --exclude=\"$pkg/cache\" --exclude=\"$pkg/code_cache\" -C /data/data \"$pkg\" 2>/dev/null'" | stream_zst "$bdir/$pkg.data.tar.zst"
    if [ "$(_ub_adb shell "[ -d \"/sdcard/Android/data/$pkg\" ] && echo Y" | tr -d '\r')" = "Y" ]; then
        _ub_adb exec-out "su -c 'tar -cf - -C /sdcard/Android/data \"$pkg\" 2>/dev/null'" | stream_zst "$bdir/$pkg.extdata.tar.zst"
    fi
done

if [ "$do_s" -eq 1 ]; then
    tf UbBkSet "$(date +%H:%M:%S)"
    raw_bytes=$((raw_bytes + $(stat -c%s "$bdir/_android_settings.txt" 2>/dev/null || echo 0)))
fi

if [ "$do_w" -eq 1 ]; then
    tf UbBkWifi "$(date +%H:%M:%S)"
    _ub_adb shell "su -c 'cat /data/misc/apexdata/com.android.wifi/WifiConfigStore.xml 2>/dev/null || cat /data/misc/wifi/WifiConfigStore.xml 2>/dev/null'" > "$bdir/_wifi_store.xml"
    if [ -s "$bdir/_wifi_store.xml" ]; then
        raw_bytes=$((raw_bytes + $(stat -c%s "$bdir/_wifi_store.xml" 2>/dev/null || echo 0)))
    else
        rm -f "$bdir/_wifi_store.xml"
    fi
fi

if [ "$do_c" -eq 1 ]; then
    tf UbBkCall "$(date +%H:%M:%S)"
    _ub_adb shell "su -c 'content query --uri content://com.android.contacts/data --projection raw_contact_id:mimetype:data1:data2'" | tr -d '\r' > "$bdir/_contacts.raw"
    _ub_adb shell "su -c 'content query --uri content://call_log/calls --projection number:date:duration:type:name'" | tr -d '\r' > "$bdir/_calls.raw"
    _ub_adb shell "su -c 'content query --uri content://sms --projection address:date:type:body:read'" | tr -d '\r' > "$bdir/_sms.raw"
    raw_bytes=$((raw_bytes + $(stat -c%s "$bdir/_contacts.raw" 2>/dev/null || echo 0) + $(stat -c%s "$bdir/_calls.raw" 2>/dev/null || echo 0) + $(stat -c%s "$bdir/_sms.raw" 2>/dev/null || echo 0)))
fi

if [ "$do_m" -eq 1 ]; then
    tf UbBkMod "$(date +%H:%M:%S)"
    if [ "$(_ub_adb shell "su -c '[ -d /data/adb/modules ] && echo Y'" | tr -d '\r')" = "Y" ]; then
        _ub_adb exec-out "su -c 'tar -cf - -C /data/adb modules 2>/dev/null'" | stream_zst "$bdir/_adb_modules.tar.zst"
    fi
fi

for fld in "${sel_folders[@]}"; do
    tf UbBkFld "$(date +%H:%M:%S)" "$fld"
    _ub_adb exec-out "su -c 'tar -cf - --exclude=\"*/.thumbnails\" -C /sdcard \"$fld\" 2>/dev/null'" | stream_zst "$bdir/_sdcard_${fld}.tar.zst"
done

if [ -f "$bdir/.raw_bytes" ]; then
    pipe_bytes=$(awk '{s+=$1} END {print s+0}' "$bdir/.raw_bytes")
    raw_bytes=$((raw_bytes + pipe_bytes))
    rm -f "$bdir/.raw_bytes"
fi

comp_bytes=$(du -sb "$bdir" | awk '{print $1}')
saved_bytes=$((raw_bytes > comp_bytes ? raw_bytes - comp_bytes : 0))
echo "------------------------------------------------------------"
tf UbDone "$(date +%H:%M:%S)" "$bdir" "$(_ub_dur "$SECONDS")"
tf UbStats "$(_ub_sz "$raw_bytes")" "$(_ub_sz "$comp_bytes")" "$(_ub_sz "$saved_bytes")"

    log "=== END run_user_backup ==="
}
