#!/bin/bash
# ==============================================================================
# GSI FLASH & SERVICE TOOL (Linux)
# Flash GSI, manage A/B slots, back up /data, service partitions.
#
# Repository: https://codeberg.org/godflesh-77/gsi-tool
# Mirror:     https://github.com/godflesh-77/gsi-tool (read-only)
# License:    MIT
# ==============================================================================

TOOL_VERSION="1.2.1"

# Determine script directory independent of CWD (matches PS $PSScriptRoot)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
cd "$SCRIPT_DIR" || { echo "Cannot cd to $SCRIPT_DIR" >&2; exit 1; }

# Build hash: only from the tool's own repo, never from a foreign CWD repo
if command -v git >/dev/null 2>&1 && [ -d "$SCRIPT_DIR/.git" ]; then
    BUILD=$(git -C "$SCRIPT_DIR" rev-parse --short HEAD 2>/dev/null || date +%Y%m%d.%H%M)
else
    BUILD=$(date +%Y%m%d.%H%M)
fi
FULL_VERSION="${TOOL_VERSION}+build.${BUILD}"

# ==============================================================================
# Configuration & Defaults
# ==============================================================================

LANG_CODE="en"
FORCE_LANG=""
SERIAL=""
STRICT_VERSIONS="no"
WAIT_ADB=15
WAIT_FASTBOOT=60
REBOOT_TIMEOUT=30
FLASH_TIMEOUT=3600
BACKUP_TIMEOUT=3600
UNPACK_TIMEOUT=3600
MARGIN_MB=256

IS_AB_DEVICE="yes"
CURRENT_SLOT="a"
LOG=""
SELECTED_FILE=""
SYSTEM_IMG=""
MENU_CHOICE=""
IN_CRITICAL=0   # 1 while super reconstruction is in progress (Ctrl+C refused)

# --- Ctrl+C handling ---------------------------------------------------------
# In critical sections (delete/create logical partitions) SIGINT is refused:
# interrupting there would leave `super` without system/product/system_ext.
on_int() {
    trap on_int INT
    echo "" >&2
    if [ "$IN_CRITICAL" -eq 1 ]; then
        log_err "Ctrl+C refused: critical super operation in progress. Wait for it to finish."
        echo "Ctrl+C refused: critical super operation in progress." >&2
        echo "DO NOT power off the device." >&2
        return
    fi
    log "Interrupted by user (Ctrl+C)"
    trap - INT
    stty sane 2>/dev/null || true
    adb kill-server </dev/null >/dev/null 2>&1 || true
    exit 130
}
trap on_int INT

# ==============================================================================
# Load Modules (pass "$@" to i18n.libsh for CLI flag parsing)
# ==============================================================================
for mod in i18n.libsh core.libsh images.libsh flash.libsh backup.libsh recover.libsh; do
    if [ ! -f "$SCRIPT_DIR/lib/$mod" ]; then
        echo "FATAL: Missing module $SCRIPT_DIR/lib/$mod" >&2
        exit 1
    fi
    source "$SCRIPT_DIR/lib/$mod" "$@"
done


# ==============================================================================
# Device Diagnostics
# ==============================================================================
show_device_info() {
    clear
    echo "==== $(t MenuCheckDev) ====" >&2
    local a_args=() f_args=()
    [ -n "$SERIAL" ] && a_args+=("-s" "$SERIAL") && f_args+=("-s" "$SERIAL")
    echo "-- ADB --" >&2
    local adb_out; adb_out=$(adb "${a_args[@]}" devices </dev/null 2>/dev/null | tr -d '')
    echo "$adb_out" >&2
    if echo "$adb_out" | grep -qE "[[:space:]](device|recovery)$"; then
        local m v b su; m=$(adb "${a_args[@]}" shell getprop ro.product.model </dev/null 2>/dev/null | tr -d '')
        v=$(adb "${a_args[@]}" shell getprop ro.build.version.release </dev/null 2>/dev/null | tr -d '')
        b=$(adb "${a_args[@]}" shell getprop ro.build.display.id </dev/null 2>/dev/null | tr -d '')
        su=$(adb "${a_args[@]}" shell "su -c id 2>/dev/null || id" </dev/null 2>/dev/null | tr -d '' | head -n1)
        echo "  Model   : ${m:-unknown}" >&2; echo "  Android : ${v:-unknown} ($b)" >&2; echo "  Shell/SU: ${su:-none}" >&2
        log "Device info (ADB): model=$m android=$v su=$su"
        local fl_raw vb_raw fl vb
        fl_raw=$(adb "${a_args[@]}" shell getprop ro.boot.flash.locked </dev/null 2>/dev/null)
        vb_raw=$(adb "${a_args[@]}" shell getprop ro.boot.verifiedbootstate </dev/null 2>/dev/null)
        fl="${fl_raw//$'\r'/}"; vb="${vb_raw//$'\r'/}"
        echo "  Flash locked: ${fl:-n/a}  Verified boot: ${vb:-n/a}" >&2
        log "Device info extra: flash.locked=$fl vboot=$vb"
    fi
    echo "" >&2; echo "-- Fastboot --" >&2
    local fb_out; fb_out=$(fastboot "${f_args[@]}" devices </dev/null 2>/dev/null | tr -d '')
    echo "$fb_out" >&2
    if echo "$fb_out" | grep -qE "fastbootd?$"; then
        local p u sc cs us; p=$(fb_getvar product); u=$(fb_getvar unlocked); sc=$(fb_getvar slot-count); cs=$(fb_getvar current-slot); us=$(fb_getvar is-userspace)
        echo "  Product : ${p:-unknown} | Unlocked: ${u:-unknown} | Slots: ${sc:-1} (${cs:-n/a}) | Userspace: ${us:-no}" >&2
        log "Device info (FB): product=$p unlocked=$u slots=$sc current=$cs userspace=$us"
    fi

    # --- Storage / super layout diagnostics (strictly read-only) ---
    if echo "$adb_out" | grep -qE "[[:space:]](device|recovery)$"; then
        echo "" >&2; echo "==== $(t DiagTitle) ====" >&2
        echo "$(t DiagDf)" >&2
        adb "${a_args[@]}" shell df -h </dev/null 2>/dev/null >&2 || true
        echo "$(t DiagMapper)" >&2
        adb "${a_args[@]}" shell "ls -1 /dev/block/mapper 2>/dev/null | grep -E 'system|product|vendor|odm'" </dev/null 2>/dev/null | tr '\n' ' ' >&2
        echo "" >&2
        if [[ "$su" == *"uid=0"* ]]; then
            echo "$(t DiagSuper)" >&2
            lp_file="$LOG_DIR/super_layout_$(date +%Y%m%d_%H%M%S)_$$.txt"
            adb "${a_args[@]}" shell lpdump </dev/null 2>/dev/null | tee "$lp_file" >&2 || true
            tf DiagSavedFmt "$lp_file" >&2
        else
            echo "$(t DiagNoLpdump)" >&2
        fi
    fi
    detect_device_profile >/dev/null 2>&1 || true
}


# ==============================================================================
# Interactive Menus & Fastbootd Connection
# ==============================================================================
show_main_menu() {
    clear; echo "$(t MainMenuTitle) $FULL_VERSION (Linux)" >&2; echo "$(t LogFile): $LOG" >&2
    echo "========================================================" >&2
    echo "  1. $(t MenuCheckDev)" >&2; echo "  2. $(t MenuBackup)" >&2
    echo "  3. $(t MenuFlash)" >&2; echo "  4. $(t MenuService)" >&2; echo "  0. $(t Exit)" >&2
    echo "========================================================" >&2
    local raw; read_prompt "$(t Input)" raw; MENU_CHOICE=$(sanitize_choice "$raw"); log "Main menu: choice=[$MENU_CHOICE]"
}
show_backup_menu() {
    clear; echo "==== $(t MenuBackup) ====" >&2
    echo "  1. $(t UserBackupMenu)" >&2; echo "  2. $(t UserRecoverMenu)" >&2
    echo "  3. $(t Backing)" >&2; echo "  4. $(t PartBackupMenu)" >&2; echo "  0. $(t Back)" >&2
    local raw; read_prompt "$(t Input)" raw; MENU_CHOICE=$(sanitize_choice "$raw"); log "Backup menu: choice=[$MENU_CHOICE]"
}
show_flash_entry_menu() {
    clear; echo "==== $(t FlashEntryTitle) ====" >&2
    echo "  1. $(t MenuFromAndroid)" >&2; echo "  2. $(t MenuFromRecovery)" >&2
    echo "  3. $(t MenuFromBoot)" >&2; echo "  4. $(t MenuAlreadyFb)" >&2; echo "  0. $(t Back)" >&2
    local raw; read_prompt "$(t Input)" raw; MENU_CHOICE=$(sanitize_choice "$raw"); log "Flash entry menu: choice=[$MENU_CHOICE]"
}
show_action_menu() {
    clear
    echo "==== $(t MenuFlash) ====" >&2
    echo "  1. $(t ActionUpdate)" >&2; echo "  2. $(t ActionReset)" >&2; echo "  3. $(t ActionSlot)" >&2
    echo "  4. $(t ActionSwitch)" >&2; echo "  5. $(t ActionDirty)" >&2; echo "  0. $(t Back)" >&2
    echo "========================================================" >&2
    local raw; read_prompt "$(t Input)" raw; MENU_CHOICE=$(sanitize_choice "$raw"); log "Action menu: choice=[$MENU_CHOICE]"
}
show_service_menu() {
    clear; echo "==== $(t MenuService) ====" >&2
    echo "  1. $(t FlashingGki)" >&2; echo "  2. $(t EmergencyFix)" >&2; echo "  3. $(t SideloadMenu)" >&2
    echo "  4. $(t MenuRecovery)" >&2; echo "  5. $(t MenuLk)" >&2
    echo "  6. $(t MenuGsiFix)" >&2; echo "  7. $(t MenuGuide)" >&2; echo "  0. $(t Back)" >&2
    local raw; read_prompt "$(t Input)" raw; MENU_CHOICE=$(sanitize_choice "$raw"); log "Service menu: choice=[$MENU_CHOICE]"
}
connect_fastbootd() {
    while true; do
        show_flash_entry_menu; local f="$MENU_CHOICE"; [ "$f" = "0" ] && return 1
        case "$f" in
            1|2) wait_for_adb && { adb_ reboot fastboot; wait_for_fastboot && return 0; } ;;
            3) wait_for_fastboot && { fb_tolerant reboot fastboot; wait_for_fastboot && return 0; } ;;
            4) wait_for_fastboot && return 0 ;;
        esac
        pause
    done
}


# ==============================================================================
# GSI Flash Orchestrator
# ==============================================================================
do_flash() {
    local mode="$1"
    log "=== Do-Flash mode=$mode ==="
    SYSTEM_IMG=""
    SYSTEM_IMG=$(select_system_image) || return
    log "Selected image: $SYSTEM_IMG"
    SYSTEM_IMG=$(resolve_system_image "$SYSTEM_IMG") || { log_err "resolve failed"; return; }
    log "Resolved image: $SYSTEM_IMG"

    case "$mode" in
        slot)
            local sc
            while true; do
                read_prompt "$(t EnterSlot)" sc
                # sanitize for slot letters only (sanitize_choice strips non-digits!)
                sc=$(printf '%s' "$sc" | tr -d '[:space:]' | tr 'A-B' 'a-b' | cut -c1)
                [ -z "$sc" ] && sc="$CURRENT_SLOT"
                if [[ "$sc" =~ ^[ab]$ ]]; then
                    break
                else
                    echo "$(t InvalidChoice)" >&2
                fi
            done
            log "Target slot: $sc"
            verify_image_sha || return
            prepare_vbmeta || return
            free_super_space "$sc" || return
            fb_flash flash "$(sys_part "$sc")" "$SYSTEM_IMG" || return
            [ "$IS_AB_DEVICE" = "yes" ] || fb erase cache || true
            if [ "$IS_AB_DEVICE" = "yes" ] && ! fb set_active "$sc"; then
                log_err "set_active $sc failed (MTK fastbootd?)"
                echo "$(t SetActiveFail)" >&2
                echo "DO NOT reboot into the flashed slot; switch slot from the bootloader." >&2
                pause
                return 1
            fi
            post_flash_reboot
            log "Flash OK (slot). Exiting."
            echo "$(t FlashOk)"; pause; exit 0
            ;;
        update)
            verify_image_sha || return
            prepare_vbmeta || return
            free_super_space "$CURRENT_SLOT" || return
            fb_flash flash "$(sys_part "$CURRENT_SLOT")" "$SYSTEM_IMG" || return
            [ "$IS_AB_DEVICE" = "yes" ] || fb erase cache || true
            post_flash_reboot
            log "Flash OK (update). Exiting."
            echo "$(t FlashOk)"; pause; exit 0
            ;;
        reset)
            verify_image_sha || return
            prepare_vbmeta || return
            free_super_space "$CURRENT_SLOT" || return
            fb -w || true
            fb_flash flash "$(sys_part "$CURRENT_SLOT")" "$SYSTEM_IMG" || return
            post_flash_reboot
            log "Flash OK (reset). Exiting."
            echo "$(t FlashOk)"; pause; exit 0
            ;;
        dirty)
            check_bootloader_unlocked || return
            fb_flash flash "$(sys_part "$CURRENT_SLOT")" "$SYSTEM_IMG" || return
            post_flash_reboot
            log "Flash OK (dirty). Exiting."
            echo "$(t FlashOk)"; pause; exit 0
            ;;
    esac
}

# ==============================================================================
# MAIN FLOW
# ==============================================================================
check_tool_versions; problems=$?
if [ "$problems" -gt 0 ]; then
    [ "$STRICT_VERSIONS" = "yes" ] && { echo "$(t StrictFail)" >&2; exit 1; }
    echo "$(t ToolsWarn)" >&2; confirm || exit 1
fi
while true; do
    show_main_menu; c="$MENU_CHOICE"
    case "$c" in
        0) log "Exit from main menu"; trap - INT; stty sane 2>/dev/null || true; adb kill-server </dev/null >/dev/null 2>&1 || true; exit 0 ;;
        1) show_device_info; pause ;;
        2) while true; do show_backup_menu; b="$MENU_CHOICE"; [ "$b" = "0" ] && break
               case "$b" in 1) run_user_backup | tee -a "$LOG" ;; 2) run_user_recover | tee -a "$LOG" ;; 3) backup_data_stream ;; 4) backup_critical_partitions ;; esac; pause
           done ;;
        3) while true; do
               show_action_menu; a="$MENU_CHOICE"; [ "$a" = "0" ] && break
               [[ "$a" =~ ^[1-5]$ ]] || continue
               connect_fastbootd || continue
               check_bootloader_unlocked || { pause; continue; }
               [ "$(get_slot_count)" = "1" ] && IS_AB_DEVICE="no" || IS_AB_DEVICE="yes"
               CURRENT_SLOT=$(get_current_slot); log "A/B=$IS_AB_DEVICE CURRENT_SLOT=$CURRENT_SLOT"
               tf ActiveSlotLine "$CURRENT_SLOT" "$IS_AB_DEVICE" >&2
               case "$a" in
                   1) do_flash update ;; 2) do_flash reset ;; 3) do_flash slot ;; 5) do_flash dirty ;;
                   4) [ "$IS_AB_DEVICE" != "yes" ] && { echo "$(t NotAb)" >&2; pause; continue; }
                      new=$([ "$CURRENT_SLOT" = "a" ] && echo b || echo a)
                      if is_userspace; then echo "$(t SetActiveWarn)" >&2; confirm "$(t SetActiveTry)" || continue; fi
                      if fb set_active "$new"; then CURRENT_SLOT="$new"; tf CurrentSlotMsg "$CURRENT_SLOT" >&2; else echo "$(t SetActiveFail)" >&2; fi; pause ;;
               esac
           done ;;
        4) while true; do show_service_menu; s="$MENU_CHOICE"; [ "$s" = "0" ] && break
               case "$s" in 1) flash_gki_cores ;; 2) emergency_slot_fix ;; 3) sideload_recovery_zip ;; 4) flash_custom_recovery ;; 5) flash_patched_lk ;; 6) apply_gsi_modem_fix ;; 7) show_device_guide ;; esac; pause
           done ;;
        *) pause ;;
    esac
done
