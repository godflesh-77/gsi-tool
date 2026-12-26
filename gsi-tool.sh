#!/bin/bash
# ==============================================================================
# GSI FLASH & SERVICE TOOL (Linux)
# Flash GSI, manage A/B slots, back up /data, service partitions.
#
# Repository: https://codeberg.org/godflesh-77/gsi-tool
# Mirror:     https://github.com/godflesh-77/gsi-tool (read-only)
# License:    MIT
# ==============================================================================

TOOL_VERSION="1.2.0"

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

# --------- defaults ---------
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

    log "Interrupted by user (Ctrl+C)"
    trap - INT
    stty sane 2>/dev/null || true
    adb kill-server >/dev/null 2>&1 || true
    exit 130
}
trap on_int INT

# ==============================================================================
# Load Modules (pass "$@" to i18n.sh for CLI flag parsing)
# ==============================================================================
for mod in i18n.sh core.sh images.sh flash.sh; do
    if [ ! -f "$SCRIPT_DIR/lib/$mod" ]; then
        echo "FATAL: Missing module $SCRIPT_DIR/lib/$mod" >&2
        exit 1
    fi
    source "$SCRIPT_DIR/lib/$mod" "$@"
done

run_user_tool() {
    local tool_script="$SCRIPT_DIR/lib/$1"
    [ ! -f "$tool_script" ] && { log_err "Missing: $tool_script"; echo "Missing $tool_script" >&2; return 1; }
    local args=(-Lang "$LANG_CODE")
    [ -n "$SERIAL" ] && args+=(-Serial "$SERIAL")
    log "=== START $1 ${args[*]} ==="
    set -o pipefail
    bash "$tool_script" "${args[@]}" 2>&1 | tee -a "$LOG"
    local rc=$?
    log "=== END $1 (rc=$rc) ==="
    return $rc
}
show_main_menu() {
    clear
    echo "$(t MainMenuTitle) $FULL_VERSION (Linux)" >&2
    echo "$(t LogFile): $LOG" >&2
    echo "========================================================" >&2
    echo "  1. $(t MenuCheckDev)" >&2
    echo "  2. $(t MenuFromAndroid)" >&2
    echo "  3. $(t MenuFromRecovery)" >&2
    echo "  4. $(t MenuFromBoot)" >&2
    echo "  5. $(t MenuAlreadyFb)" >&2
    echo "  6. $(t ServiceMenu)" >&2
    echo "  0. $(t Exit)" >&2
    echo "========================================================" >&2
    local raw
    read -rp "$(t Input)" raw
    MENU_CHOICE=$(sanitize_choice "$raw")
    log "Main menu: choice=[$MENU_CHOICE]"
}

show_action_menu() {
    clear
    tf ActiveSlotLine "$CURRENT_SLOT" "$IS_AB_DEVICE" >&2
    echo "========================================================" >&2
    echo "  1. $(t ActionUpdate)" >&2
    echo "  2. $(t ActionReset)" >&2
    echo "  3. $(t ActionSlot)" >&2
    echo "  4. $(t ActionSwitch)" >&2
    echo "  5. $(t ActionDirty)" >&2
    echo "  0. $(t Back)" >&2
    echo "========================================================" >&2
    local raw
    read -rp "$(t Input)" raw
    MENU_CHOICE=$(sanitize_choice "$raw")
    log "Action menu: choice=[$MENU_CHOICE]"
}

show_service_menu() {
    clear
    echo "==== $(t ServiceMenu) ====" >&2
    echo "  1. $(t Backing)" >&2
    echo "  2. $(t FlashingGki)" >&2
    echo "  3. $(t EmergencyFix)" >&2
    echo "  4. $(t PartBackupMenu)" >&2
    echo "  5. $(t SideloadMenu)" >&2
    echo "  6. $(t UserBackupMenu)" >&2
    echo "  7. $(t UserRecoverMenu)" >&2
    echo "  0. $(t Back)" >&2
    local raw
    read -rp "$(t Input)" raw
    MENU_CHOICE=$(sanitize_choice "$raw")
    log "Service menu: choice=[$MENU_CHOICE]"
}

# ==============================================================================
# Do-Flash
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
                read -rp "$(t EnterSlot)" sc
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
            fb reboot
            log "Flash OK (slot). Exiting."
            echo "$(t FlashOk)"; pause; exit 0
            ;;
        update)
            verify_image_sha || return
            prepare_vbmeta || return
            free_super_space "$CURRENT_SLOT" || return
            fb_flash flash "$(sys_part "$CURRENT_SLOT")" "$SYSTEM_IMG" || return
            [ "$IS_AB_DEVICE" = "yes" ] || fb erase cache || true
            fb reboot
            log "Flash OK (update). Exiting."
            echo "$(t FlashOk)"; pause; exit 0
            ;;
        reset)
            verify_image_sha || return
            prepare_vbmeta || return
            free_super_space "$CURRENT_SLOT" || return
            fb -w || true
            fb_flash flash "$(sys_part "$CURRENT_SLOT")" "$SYSTEM_IMG" || return
            fb reboot
            log "Flash OK (reset). Exiting."
            echo "$(t FlashOk)"; pause; exit 0
            ;;
        dirty)
            check_bootloader_unlocked || return
            fb_flash flash "$(sys_part "$CURRENT_SLOT")" "$SYSTEM_IMG" || return
            fb reboot
            log "Flash OK (dirty). Exiting."
            echo "$(t FlashOk)"; pause; exit 0
            ;;
    esac
}

# ==============================================================================
# MAIN FLOW
# ==============================================================================
check_tool_versions
problems=$?
if [ "$problems" -gt 0 ]; then
    if [ "$STRICT_VERSIONS" = "yes" ]; then
        echo "$(t StrictFail)" >&2
        log_err "Strict version check failed ($problems problem(s)); aborting"
        exit 1
    fi
    echo "$(t ToolsWarn)" >&2
    confirm || exit 1
fi

while true; do
    PROCEED=0
    while [ $PROCEED -eq 0 ]; do
        show_main_menu
        c="$MENU_CHOICE"
        case "$c" in
            0) log "Exit from main menu"; trap - INT; stty sane 2>/dev/null || true; adb kill-server >/dev/null 2>&1 || true; exit 0 ;;
            6)
                while true; do
                    show_service_menu
                    s="$MENU_CHOICE"
                    [ "$s" = "0" ] && break
                    case "$s" in
                        1) backup_data_stream ;;
                        2) flash_gki_cores ;;
                        3) emergency_slot_fix ;;
                        5) sideload_recovery_zip ;;
                        6) run_user_tool backup.sh ;;
                        7) run_user_tool recover.sh ;;
                        4) backup_critical_partitions ;;
                        *) log "Unknown service choice: [$s]" ;;
                    esac
                done
                ;;
            5) wait_for_fastboot && PROCEED=1 ;;
            4) wait_for_fastboot && { fb_tolerant reboot fastboot; wait_for_fastboot && PROCEED=1; } ;;
            3) wait_for_adb && { adb_ reboot fastboot; wait_for_fastboot && PROCEED=1; } ;;
            2) wait_for_adb && { adb_ reboot fastboot; wait_for_fastboot && PROCEED=1; } ;;
            1)
                echo "-- ADB --" >&2
                if [ -n "$SERIAL" ]; then adb -s "$SERIAL" devices </dev/null; else adb devices </dev/null; fi
                echo "-- Fastboot --" >&2
                if [ -n "$SERIAL" ]; then fastboot -s "$SERIAL" devices </dev/null; else fastboot devices </dev/null; fi
                ;;
            *) log "Unknown main menu choice: [$c]" ;;
        esac
        [ $PROCEED -eq 0 ] && pause
    done

    check_bootloader_unlocked || { pause; continue; }
    [ "$(get_slot_count)" = "1" ] && IS_AB_DEVICE="no" || IS_AB_DEVICE="yes"
    CURRENT_SLOT=$(get_current_slot)
    log "A/B=$IS_AB_DEVICE CURRENT_SLOT=$CURRENT_SLOT"

    BACK=0
    while [ $BACK -eq 0 ]; do
        show_action_menu
        a="$MENU_CHOICE"
        case "$a" in
            0) log "Back to main menu"; BACK=1 ;;
            4)
                if [ "$IS_AB_DEVICE" != "yes" ]; then echo "$(t NotAb)" >&2; pause; continue; fi
                new=$([ "$CURRENT_SLOT" = "a" ] && echo b || echo a)
                if is_userspace; then
                    log_warn "set_active in fastbootd: may fail on MTK"
                    echo "$(t SetActiveWarn)" >&2
                    confirm "$(t SetActiveTry)" || continue
                fi
                if fb set_active "$new"; then
                    CURRENT_SLOT="$new"
                    log "Switched active slot to $CURRENT_SLOT"
                    tf CurrentSlotMsg "$CURRENT_SLOT" >&2
                else
                    log_err "set_active $new FAILED"
                    echo "$(t SetActiveFail)" >&2
                fi
                pause
                ;;
            1) do_flash update ;;
            2) do_flash reset ;;
            3) do_flash slot ;;
            5) do_flash dirty ;;
            *) log "Unknown action menu choice: [$a]" ;;
        esac
    done
done
