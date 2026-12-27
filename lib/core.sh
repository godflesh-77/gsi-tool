log()      { local l="[$(date '+%H:%M:%S')] [INFO]  $*"; echo "$l" >&2; echo "$l" >> "$LOG"; }
log_warn() { local l="[$(date '+%H:%M:%S')] [WARN]  $*"; echo "$l" >&2; echo "$l" >> "$LOG"; }
log_err()  { local l="[$(date '+%H:%M:%S')] [ERROR] $*"; echo "$l" >&2; echo "$l" >> "$LOG"; }
log_raw()  { [ -n "$1" ] && echo "$1" >> "$LOG"; }

pause() { read -rp "$(t PressKey)" _; }

confirm() {
    local prompt="${1:-$(t EnterConfirm)}"
    local r
    read -rp "$prompt " r
    local res=0
    [[ "$r" =~ ^[Yy]$ ]] && res=1
    log "Confirm '$prompt' -> $res"
    return $((1-res))
}

# Sanitize user input from `read`: strip CR, ESC, control chars, whitespace.
# Keep only the first digit. Handles terminals that send CRLF or embed
# escape sequences from `clear` into the captured string.
sanitize_choice() {
    local raw="$1"
    raw="${raw//$'\r'/}"
    raw="${raw//$'\n'/}"
    raw="${raw//$'\033'/}"
    raw="${raw//[!0-9]/}"
    echo "${raw:0:1}"
}

# ==============================================================================
# Version compare helper: version_ge A B → 0 if A >= B
# ==============================================================================
version_ge() {
    local a="$1" b="$2"
    while [ "$(printf '%s' "$a" | tr -cd '.' | wc -c)" -lt 2 ]; do a="${a}.0"; done
    while [ "$(printf '%s' "$b" | tr -cd '.' | wc -c)" -lt 2 ]; do b="${b}.0"; done
    local first
    first=$(printf '%s\n%s\n' "$a" "$b" | sort -V | head -n1)
    [ "$first" = "$b" ]
}

# ==============================================================================
# Decompression with pv progress
# ==============================================================================
decompress_with_progress() {
    local src="$1" out="$2"; shift 2
    local total rc
    total=$(stat -c%s "$src" 2>/dev/null || echo 0)
    if command -v pv >/dev/null 2>&1 && [ -t 2 ]; then
        set -o pipefail
        "$@" "$src" | pv -s "$total" -N "$(t UnpackProgress)" > "$out"
        rc=$?
        set +o pipefail
    else
        "$@" "$src" > "$out"
        rc=$?
    fi
    if [ "$rc" -ne 0 ]; then
        rm -f "$out"
        return "$rc"
    fi
    return 0
}

# ==============================================================================
# Tool version check
# ==============================================================================
check_tool_versions() {
    echo "$(t ToolCheck)" >&2
    log "Tool version check (strict=$STRICT_VERSIONS)"
    local problems=0

    if ! command -v adb >/dev/null 2>&1; then
        echo "  adb      : $(t ToolMissing)" >&2
        log_err "adb not found"
        problems=$((problems+1))
    else
        local adb_v
        adb_v=$(adb --version </dev/null 2>/dev/null | grep -oE 'Version [0-9]+\.[0-9]+\.[0-9]+' | head -1 | awk '{print $2}')
        if [ -z "$adb_v" ]; then
            echo "  adb      : $(t VersionUnknown)  ($(command -v adb))" >&2
            log_warn "adb version unknown"
            problems=$((problems+1))
        elif ! version_ge "$adb_v" "33.0.0"; then
            echo "  adb      : $adb_v  $(tf VersionTooOld 33.0.0)" >&2
            log_warn "adb version too old: $adb_v (need >= 33.0.0)"
            problems=$((problems+1))
        else
            echo "  adb      : $adb_v  ($(command -v adb))" >&2
            log "adb: $adb_v"
        fi
    fi

    if ! command -v fastboot >/dev/null 2>&1; then
        echo "  fastboot : $(t ToolMissing)" >&2
        log_err "fastboot not found"
        problems=$((problems+1))
    else
        local fb_v
        fb_v=$(fastboot --version </dev/null 2>/dev/null | head -1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
        if [ -z "$fb_v" ]; then
            echo "  fastboot : $(t VersionUnknown)  ($(command -v fastboot))" >&2
            log_warn "fastboot version unknown"
            problems=$((problems+1))
        elif ! version_ge "$fb_v" "33.0.0"; then
            echo "  fastboot : $fb_v  $(tf VersionTooOld 33.0.0)" >&2
            log_warn "fastboot version too old: $fb_v (need >= 33.0.0)"
            problems=$((problems+1))
        else
            echo "  fastboot : $fb_v  ($(command -v fastboot))" >&2
            log "fastboot: $fb_v"
        fi
    fi

    # 7-Zip: optional on Linux. If present but version unparseable — not fatal.
    if command -v 7z >/dev/null 2>&1; then
        local sz_v
        sz_v=$(7z </dev/null 2>&1 | head -1 | grep -oE '[0-9]+\.[0-9]+' | head -1)
        if [ -z "$sz_v" ]; then
            echo "  7-Zip    : $(t VersionUnknown)  (optional on Linux)" >&2
            log "7-Zip present but version unparseable (optional on Linux)"
        elif ! version_ge "$sz_v" "22.00"; then
            echo "  7-Zip    : $sz_v  $(tf VersionTooOld 22.00)" >&2
            log_warn "7-Zip version too old: $sz_v (need >= 22.00)"
            problems=$((problems+1))
        else
            echo "  7-Zip    : $sz_v  ($(command -v 7z))" >&2
            log "7-Zip: $sz_v"
        fi
    else
        echo "  7-Zip    : $(t ToolMissing)  (not required on Linux)" >&2
        log "7-Zip not found (not required on Linux)"
    fi

    if command -v zstd >/dev/null 2>&1; then
        local z_v
        z_v=$(zstd --version </dev/null 2>/dev/null | grep -oE 'v[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1 | tr -d 'v')
        if [ -z "$z_v" ]; then
            echo "  zstd     : $(t VersionUnknown)  ($(command -v zstd))" >&2
            log_warn "zstd version unknown"
            problems=$((problems+1))
        elif ! version_ge "$z_v" "1.0"; then
            echo "  zstd     : $z_v  $(tf VersionTooOld 1.0)" >&2
            log_warn "zstd version too old: $z_v (need >= 1.0)"
            problems=$((problems+1))
        else
            echo "  zstd     : $z_v  ($(command -v zstd))" >&2
            log "zstd: $z_v"
        fi
    fi

    if ! command -v timeout >/dev/null 2>&1; then
        echo "  timeout  : $(t ToolMissing)" >&2
        log_err "timeout not found"
        problems=$((problems+1))
    fi
    if ! command -v od >/dev/null 2>&1; then
        echo "  od       : $(t ToolMissing)" >&2
        log_err "od not found"
        problems=$((problems+1))
    fi

    return "$problems"
}

# ==============================================================================
# Wait helpers
# ==============================================================================
wait_for_adb() {
    local tmo=${1:-$WAIT_ADB} c=0
    echo -n "$(t WaitAdb)" >&2
    while [ $c -lt $tmo ]; do
        local devs
        if [ -n "$SERIAL" ]; then
            devs=$(adb -s "$SERIAL" devices 2>/dev/null | tail -n +2 | tr -d '\r' | grep -E '\s(device|recovery)$' || true)
        else
            devs=$(adb devices 2>/dev/null | tail -n +2 | tr -d '\r' | grep -E '\s(device|recovery)$' || true)
        fi
        if [ -n "$devs" ]; then
            echo " $(t Ok)" >&2
            log "ADB found: $(echo "$devs" | awk '{print $1}' | tr '\n' ',')"
            return 0
        fi
        echo -n "." >&2; sleep 1; c=$((c+1))
    done
    echo " $(t Timeout)" >&2
    log_err "Wait-Adb TIMEOUT ($tmo s)"
    return 1
}

wait_for_fastboot() {
    local tmo=${1:-$WAIT_FASTBOOT} c=0
    echo -n "$(t WaitFastboot)" >&2
    while [ $c -lt $tmo ]; do
        local devs
        if [ -n "$SERIAL" ]; then
            devs=$(fastboot -s "$SERIAL" devices 2>/dev/null | tr -d '\r' | grep -E 'fastbootd?$' || true)
        else
            devs=$(fastboot devices 2>/dev/null | tr -d '\r' | grep -E 'fastbootd?$' || true)
        fi
        if [ -n "$devs" ]; then
            echo " $(t Ok)" >&2
            log "Fastboot found: $(echo "$devs" | awk '{print $1}' | tr '\n' ',')"
            return 0
        fi
        echo -n "." >&2; sleep 1; c=$((c+1))
    done
    echo " $(t Timeout)" >&2
    log_err "Wait-Fastboot TIMEOUT ($tmo s)"
    return 1
}

# ==============================================================================
# Fastboot / ADB wrappers
# ==============================================================================
fb() {
    local args=()
    [ -n "$SERIAL" ] && args+=("-s" "$SERIAL")
    args+=("$@")
    log "fastboot ${*}"
    local out
    out=$(timeout "$REBOOT_TIMEOUT" fastboot "${args[@]}" 2>&1)
    local rc=$?
    [ -n "$out" ] && log_raw "  fb: $out"
    if [ $rc -eq 124 ]; then log_err "fastboot TIMEOUT after ${REBOOT_TIMEOUT}s"; return 1; fi
    if [ $rc -ne 0 ]; then log_warn "fastboot exit: $rc"; return 1; fi
    return 0
}

fb_tolerant() {
    local args=()
    [ -n "$SERIAL" ] && args+=("-s" "$SERIAL")
    args+=("$@")
    log "fastboot (tolerant) ${*}"
    local out
    out=$(timeout "$REBOOT_TIMEOUT" fastboot "${args[@]}" 2>&1)
    local rc=$?
    [ -n "$out" ] && log_raw "  fb: $out"
    if [ $rc -eq 124 ]; then log_err "fastboot TIMEOUT after ${REBOOT_TIMEOUT}s"; return 1; fi
    log "fastboot (tolerant) exit=$rc (ignored)"
    return 0
}

adb_() {
    local args=()
    [ -n "$SERIAL" ] && args+=("-s" "$SERIAL")
    args+=("$@")
    log "adb ${*}"
    local out
    out=$(adb "${args[@]}" 2>&1)
    local rc=$?
    [ -n "$out" ] && log_raw "  adb: $out"
    [ $rc -ne 0 ] && { log_warn "adb exit: $rc"; return 1; }
    return 0
}

fb_flash() {
    local args=()
    [ -n "$SERIAL" ] && args+=("-s" "$SERIAL")
    args+=("$@")
    log "fastboot (flash) ${*}"
    local out
    out=$(timeout "$FLASH_TIMEOUT" fastboot "${args[@]}" 2>&1)
    local rc=$?
    [ -n "$out" ] && log_raw "  fb: $out"
    if [ $rc -eq 124 ]; then
        log_err "fb_flash TIMEOUT after ${FLASH_TIMEOUT}s"
        echo "========================================================" >&2
        echo "$(t Error): fastboot $* -- TIMEOUT" >&2
        echo "See log: $LOG" >&2
        echo "DO NOT REBOOT the device." >&2
        echo "========================================================" >&2
        return 1
    fi
    if [ $rc -ne 0 ]; then
        log_err "fb_flash FAILED: fastboot $*"
        echo "========================================================" >&2
        echo "$(t Error): fastboot $* -- FAILED" >&2
        echo "See log: $LOG" >&2
        echo "DO NOT REBOOT the device." >&2
        echo "========================================================" >&2
        return 1
    fi
    log "fb_flash OK: fastboot $*"
    return 0
}

# ==============================================================================
# Fastboot var helpers
# ==============================================================================
fb_getvar() {
    local name="$1"
    local raw
    if [ -n "$SERIAL" ]; then
        raw=$(fastboot -s "$SERIAL" getvar "$name" 2>&1)
    else
        raw=$(fastboot getvar "$name" 2>&1)
    fi
    if [[ "$raw" =~ $name:[[:space:]]*([^[:space:]]+) ]]; then
        echo "${BASH_REMATCH[1]}" | tr -d '\r'
    fi
}

get_current_slot() {
    local v
    v=$(fb_getvar current-slot)
    log "current-slot = $v"
    if [[ "$v" =~ ^[ab] ]]; then echo "${v:0:1}"; return; fi
    log_warn "current-slot not detected, fallback 'a'"
    echo "a"
}

get_slot_count() {
    local v
    v=$(fb_getvar slot-count)
    log "slot-count = $v"
    echo "${v:-2}"
}

is_userspace() {
    local v
    v=$(fb_getvar is-userspace)
    log "is-userspace = $v"
    [ "$v" = "yes" ]
}

check_bootloader_unlocked() {
    echo "$(t CheckingBl)" >&2
    local u s a
    u=$(fb_getvar unlocked)
    s=$(fb_getvar secure)
    a=$(fb_getvar get_unlock_ability)
    log "Bootloader: unlocked=$u secure=$s get_unlock_ability=$a"
    if [ "$u" = "yes" ] || [ "$s" = "no" ]; then
        echo "  $(t BlUnlocked)" >&2
        log "Bootloader UNLOCKED"
        return 0
    fi
    if [ "$a" = "0" ]; then
        echo "  $(t BlOemDisabled)" >&2
        log_err "OEM Unlock disabled"
        return 1
    fi
    echo "  $(t BlLocked)" >&2
    log_err "Bootloader LOCKED"
    return 1
}

sys_part() {
    if [ "$IS_AB_DEVICE" = "yes" ]; then echo "system_$1"; else echo "system"; fi
}

# ==============================================================================
# Image helpers (sparse-aware)
# ==============================================================================
