prepare_vbmeta() {
    if [ ! -f "vbmeta.img" ]; then
        log_warn "vbmeta.img not found"
        echo "$(t VbMissing)" >&2
        confirm "$(t VbContinueNo)"; return $?
    fi
    if is_userspace; then
        log_warn "in fastbootd, vbmeta is physical"
        echo "$(t VbInUserspace)" >&2
    fi
    log "vbmeta.img found, will flash after image verification"
    VBMETA_PENDING=1
    return 0
}

flash_vbmeta() {
    [ "$VBMETA_PENDING" -eq 1 ] || return 0
    log "Flashing vbmeta"
    echo "$(t VbFlashing)" >&2
    if ! fb_flash --disable-verity --disable-verification flash vbmeta vbmeta.img; then
        VBMETA_PENDING=0
        confirm "$(t VbContinueNo)"; return $?
    fi
    if [ -f "vbmeta_system.img" ]; then
        log "Flashing vbmeta_system"
        echo "$(t VbFlashing)" >&2
        if ! fb_flash --disable-verity --disable-verification flash vbmeta_system vbmeta_system.img; then
            VBMETA_PENDING=0
            confirm "$(t VbContinueNo)"; return $?
        fi
        log "vbmeta_system flashed OK"
    fi
    VBMETA_PENDING=0
    log "vbmeta flashed OK"; return 0
}

# ==============================================================================
# Free super space
# ==============================================================================
free_super_space() {
    local slot="${1:-$CURRENT_SLOT}"
    log "=== free_super_space slot=$slot ==="
    [ -n "$SYSTEM_IMG" ] && [ -f "$SYSTEM_IMG" ] || { log_err "SYSTEM_IMG not set"; return 1; }

    local integrity
    integrity=$(test_sparse_integrity "$SYSTEM_IMG")
    log "Sparse integrity: $integrity"
    if [[ "$integrity" =~ ^suspect: ]]; then
        echo "Sparse image looks suspicious: $integrity" >&2
        confirm "$(t ContinueAnyway)" || return 1
    fi

    local raw part
    raw=$(get_image_size "$SYSTEM_IMG")
    [ "$raw" -le 0 ] && { log_err "Cannot detect image size"; return 1; }
    part=$(calc_partition_size "$raw")
    log "raw=$raw part=$part (margin=${MARGIN_MB}MB)"
    echo "raw=$raw, part=$part (margin=${MARGIN_MB}MB)" >&2

    verify_image_sha || return 1

    local tpart opp
    tpart=$(sys_part "$slot")
    opp=$([ "$slot" = "a" ] && echo b || echo a)

    # All confirmations happen HERE, while we are still in the bootloader:
    # vbmeta is a physical partition and cannot be flashed from fastbootd.
    echo "--------------------------------------------------------" >&2
    echo "$(t RebuildSuper)" >&2
    tf TargetPart "$tpart" >&2
    tf NewSize "$part" >&2
    echo "  $(t NotTouching)" >&2
    echo "--------------------------------------------------------" >&2
    confirm || { log "Rebuild cancelled by user"; return 1; }

    if [ "$part" -gt $((4 * 1024 * 1024 * 1024)) ]; then
        echo "$(t SuperBigWarn)" >&2
        confirm || return 1
    fi

    flash_vbmeta || return 1

    if ! is_userspace; then
        echo "$(t RebootToFb)" >&2
        log "$(t NotInFbReboot)"
        fb_tolerant reboot fastboot || true
        wait_for_fastboot || return 1
    fi

    # --- critical section: Ctrl+C refused from here until create finishes ---
    IN_CRITICAL=1
    log "Deleting system/product/system_ext in slots $slot/$opp"
    if [ "$IS_AB_DEVICE" = "yes" ]; then
        for s in "$slot" "$opp"; do
            for p in system product system_ext; do
                fb delete-logical-partition "${p}_${s}" || true
            done
        done
    else
        for p in system product system_ext; do
            fb delete-logical-partition "$p" || true
        done
    fi

    log "Creating $tpart size=$part"
    echo "Creating $tpart ($part bytes)..." >&2
    if ! fb create-logical-partition "$tpart" "$part"; then
        IN_CRITICAL=0
        log_err "create-logical-partition failed"
        echo "$(t CreateFailed)" >&2
        echo "$(t CreateFailed2)" >&2
        return 1
    fi
    IN_CRITICAL=0
    log "Partition $tpart recreated: $part bytes"
    return 0
}

# ==============================================================================
# Backup /data via ADB stream
# ==============================================================================
backup_data_stream() {
    clear
    log "=== Backup-DataStream ==="
    echo "$(t BackupTitle)" >&2

    wait_for_adb || { pause; return 1; }
    echo "$(t BackupWarning)" >&2
    echo "$(t BackupCriticalWarn)" >&2
    echo "$(t BackupCriticalHint)" >&2

    log "Mount check: /data"
    local marr=()
    [ -n "$SERIAL" ] && marr+=("-s" "$SERIAL")
    marr+=("shell" "mount | grep -E '/data|f2fs|ext4' || true")
    local mout
    mout=$(timeout 15 adb "${marr[@]}" 2>&1 | tr -d '\r' || true)
    [ -n "$mout" ] && log_raw "mount: $mout"
    echo "$(t BackupMountOk)" >&2
    confirm "$(t BackupMountAsk)" || { log "Backup cancelled at mount prompt"; return 1; }

    local excludes="--exclude=media --exclude=dalvik-cache --exclude=tombstones --exclude=dropbox"
    local parr=()
    [ -n "$SERIAL" ] && parr+=("-s" "$SERIAL")
    parr+=("shell" "echo ADB_OK; if tar --help 2>&1 | grep -q -- '--exclude'; then echo RC=0; else echo RC=1; fi")
    local pout
    pout=$(timeout 20 adb "${parr[@]}" 2>&1 | tr -d '\r' || true)
    if [[ ! "$pout" =~ ADB_OK ]]; then
        log_err "adb shell probe failed (adb lost connection?)"
        echo "$(t BackupFailed) $LOG" >&2
        pause; return 1
    fi
    if [[ ! "$pout" =~ RC=0 ]]; then
        log_warn "tar --exclude not supported, full backup"
        echo "$(t BackupNoExcl)" >&2
        excludes=""
    fi

    local bdir="$SCRIPT_DIR/backups/data_$(date +%Y%m%d_%H%M%S)"
    mkdir -p "$bdir"
    local bfile="$bdir/userdata_backup"
    local remote_tar="tar -c -C /data $excludes ."

    local sarr=()
    [ -n "$SERIAL" ] && sarr+=("-s" "$SERIAL")
    sarr+=("exec-out" "$remote_tar")

    log "Backup stream start (timeout ${BACKUP_TIMEOUT}s): $remote_tar"

    if command -v pv >/dev/null 2>&1 && command -v lz4 >/dev/null 2>&1; then
        set -o pipefail
        timeout "$BACKUP_TIMEOUT" adb "${sarr[@]}" 2>>"$LOG" | pv -N "$(t BackupProgress)" | lz4 -9 > "${bfile}.tar.lz4"
        local rc_array=("${PIPESTATUS[@]}")
        set +o pipefail
        local adb_rc=${rc_array[0]}
        local pv_rc=${rc_array[1]}
        local lz4_rc=${rc_array[2]}

        if [ "$adb_rc" -eq 124 ]; then
            log_err "backup TIMEOUT after ${BACKUP_TIMEOUT}s (adb killed by timeout)"
            rm -f "${bfile}.tar.lz4"
            echo "$(t BackupFailed) $LOG" >&2
            pause; return 1
        fi
        if [ "$adb_rc" -ne 0 ] || [ "$lz4_rc" -ne 0 ]; then
            log_err "backup failed (adb=$adb_rc pv=$pv_rc lz4=$lz4_rc)"
            rm -f "${bfile}.tar.lz4"
            echo "$(t BackupFailed) $LOG" >&2
            pause; return 1
        fi
        local sz
        sz=$(stat -c%s "${bfile}.tar.lz4" 2>/dev/null || echo 0)
        if [ "$sz" -eq 0 ]; then
            log_err "backup produced 0-byte archive"
            rm -f "${bfile}.tar.lz4"
            echo "$(t BackupFailed) $LOG" >&2
            pause; return 1
        fi
        log "Backup OK: ${bfile}.tar.lz4 ($sz bytes)"
        tf BackupDone "${bfile}.tar.lz4" >&2
    else
        set -o pipefail
        timeout "$BACKUP_TIMEOUT" adb "${sarr[@]}" 2>>"$LOG" | gzip -9 > "${bfile}.tar.gz"
        local rc_array=("${PIPESTATUS[@]}")
        set +o pipefail
        local adb_rc=${rc_array[0]}
        local gz_rc=${rc_array[1]}

        if [ "$adb_rc" -eq 124 ]; then
            log_err "backup TIMEOUT after ${BACKUP_TIMEOUT}s (adb killed by timeout)"
            rm -f "${bfile}.tar.gz"
            echo "$(t BackupFailed) $LOG" >&2
            pause; return 1
        fi
        if [ "$adb_rc" -ne 0 ] || [ "$gz_rc" -ne 0 ]; then
            log_err "backup failed (adb=$adb_rc gzip=$gz_rc)"
            rm -f "${bfile}.tar.gz"
            echo "$(t BackupFailed) $LOG" >&2
            pause; return 1
        fi
        local sz
        sz=$(stat -c%s "${bfile}.tar.gz" 2>/dev/null || echo 0)
        if [ "$sz" -eq 0 ]; then
            log_err "backup produced 0-byte archive"
            rm -f "${bfile}.tar.gz"
            echo "$(t BackupFailed) $LOG" >&2
            pause; return 1
        fi
        log "Backup OK: ${bfile}.tar.gz ($sz bytes)"
        tf BackupDone "${bfile}.tar.gz" >&2
    fi
    ls -lh "$bdir" >&2
    pause
}

# ==============================================================================
# GKI kernels
# ==============================================================================
# ==============================================================================
# Backup critical partitions (nvram/persist/modemst/...) via adb exec-out dd + gzip
# Requires root (adb shell id → uid=0).
# ==============================================================================
backup_critical_partitions() {
    clear
    log "=== Backup-CriticalPartitions ==="
    echo "$(t PartBackupTitle)" >&2
    echo "$(t PartBackupInfo)"  >&2

    wait_for_adb || { pause; return 1; }

    # Root check
    # NOTE: call adb directly, NOT via adb_() - the wrapper swallows command
    # stdout (by design since 1.0.0) and only emits its own log line, so
    # $(adb_ ...) would capture the log instead of the output.
    local id_out
    local id_args=()
    [ -n "$SERIAL" ] && id_args+=("-s" "$SERIAL")
    id_args+=("shell" "id")
    id_out=$(adb "${id_args[@]}" 2>/dev/null || true)
    log "root check: $id_out"
    if [[ "$id_out" != *"uid=0"* ]]; then
        log_err "root required (id: $id_out)"
        echo "$(t PartBackupRootWarn)" >&2
        echo "$(t PartBackupNoRoot)"   >&2
        pause; return 1
    fi

    local bdir="$SCRIPT_DIR/backups/partitions_$(date +%Y%m%d_%H%M%S)"
    mkdir -p "$bdir"
    log "Partition backup target: $bdir"

    local parts=(nvram persist modemst1 modemst2 fsg fsc misc bluetooth oem)
    local meta="$bdir/metadata.txt"
    {
        echo "Generated: $(date '+%Y-%m-%d %H:%M:%S')"
        echo "Tool version: $TOOL_VERSION"
        echo "Serial: ${SERIAL:-(auto)}"
        echo ""
        printf "%-12s %14s  %s\n" "Partition" "Size(bytes)" "SHA256"
    } > "$meta"

    local ok_count=0
    local p

    for p in "${parts[@]}"; do
        # existence check
        # (direct adb call - same reason as the root check above)
        local chk
        local chk_args=()
        [ -n "$SERIAL" ] && chk_args+=("-s" "$SERIAL")
        chk_args+=("shell" "[ -e /dev/block/by-name/$p ] && echo YES || echo NO")
        chk=$(adb "${chk_args[@]}" 2>/dev/null || true)
        if [[ "$chk" != *"YES"* ]]; then
            log_warn "Partition not present: $p"
            tf PartBackupNoPart "$p" >&2
            continue
        fi

        tf PartBackupProgress "$p" >&2
        local out="$bdir/$p.img.gz"
        local adb_pipe=()
        [ -n "$SERIAL" ] && adb_pipe+=("-s" "$SERIAL")
        adb_pipe+=("exec-out" "dd if=/dev/block/by-name/$p bs=1M 2>/dev/null")

        set -o pipefail
        adb "${adb_pipe[@]}" 2>>"$LOG" | gzip -9 > "$out"
        local pipe_rc=("${PIPESTATUS[@]}")
        set +o pipefail
        local adb_rc=${pipe_rc[0]:-1}
        local gz_rc=${pipe_rc[1]:-1}
        if [ "$adb_rc" -ne 0 ] || [ "$gz_rc" -ne 0 ]; then
            log_err "dd/gzip failed for $p (adb=$adb_rc gz=$gz_rc)"
            rm -f "$out"
            continue
        fi
        local csz
        csz=$(stat -c%s "$out" 2>/dev/null || echo 0)
        if [ "$csz" -eq 0 ]; then
            log_warn "Zero bytes for $p"
            rm -f "$out"
            continue
        fi

        local sha
        sha=$(sha256sum "$out" | awk '{print $1}')
        log "Backup OK: $p -> $out ($csz gz, sha=$sha)"
        printf "%-12s %14s  %s\n" "$p.gz" "$csz" "$sha" >> "$meta"
        ok_count=$((ok_count+1))
    done

    log "Metadata written: $meta"
    if [ "$ok_count" -gt 0 ]; then
        tf PartBackupDone "$ok_count" "$bdir" >&2
    else
        tf PartBackupFailed "no partitions backed up" >&2
    fi
    pause
}

# ==============================================================================
# Sideload recovery ZIP (.zip) via adb
# ==============================================================================
sideload_recovery_zip() {
    clear
    log "=== Sideload-Recovery-ZIP ==="
    echo "$(t SideloadTitle)" >&2

    while true; do
        if ! interactive_file_select "*.zip" "$(t SideloadSelect)"; then
            return 1
        fi
        local zip_file="$SELECTED_FILE"
        log "Selected ZIP: $zip_file"

        echo "$(t SideloadReady)" >&2
        local ans
        read -rp "> " ans
        if [[ "$ans" =~ ^[Rr]eboot ]]; then
            log "Rebooting to sideload mode"
            echo "$(t SideloadReboot)" >&2
            adb_ reboot sideload || true
            sleep 5 # время на перезагрузку и поднятие демона
        else
            echo "$(t SideloadManual)" >&2
        fi

        # wait for the device to reappear (up to 30 s), else skip cleanly
        local w=0 st=""
        while [ $w -lt 30 ]; do
            local a=()
            [ -n "$SERIAL" ] && a+=("-s" "$SERIAL")
            st=$(adb "${a[@]}" get-state 2>/dev/null || true)
            [ "$st" = "device" ] && break
            sleep 1; w=$((w+1))
        done
        if [ "$st" != "device" ]; then
            log_err "no adb device after reboot (state: '$st')"
            tf SideloadFailed "$(basename "$zip_file")" >&2
            if ! confirm "$(t SideloadAnother)"; then break; fi
            continue
        fi

        local sarr=()
        [ -n "$SERIAL" ] && sarr+=("-s" "$SERIAL")
        sarr+=("sideload" "$zip_file")

        log "adb sideload $zip_file"
        tf Sideloading "$(basename "$zip_file")" >&2

        local tmp_log
        tmp_log=$(mktemp)
        adb "${sarr[@]}" 2>&1 | tee "$tmp_log"
        local rc=${PIPESTATUS[0]}

        if [ $rc -eq 0 ] && grep -q "Total xfer: 1.00x" "$tmp_log"; then
            log "Sideload OK: $zip_file"
            tf SideloadDone "$(basename "$zip_file")" >&2
        else
            log_err "Sideload failed: $zip_file (rc=$rc)"
            tf SideloadFailed "$(basename "$zip_file")" >&2
        fi
        rm -f "$tmp_log"

        if ! confirm "$(t SideloadAnother)"; then
            break
        fi
    done
    pause
}

flash_gki_cores() {
    clear
    log "=== Install-GkiKernels ==="
    local boot_file="" vendor_file=""
    interactive_file_select "boot*.img" "$(t SelectBoot)" || { pause; return 1; }
    boot_file="$SELECTED_FILE"
    interactive_file_select "vendor_boot*.img" "$(t SelectVendor)" || { pause; return 1; }
    vendor_file="$SELECTED_FILE"
    log "boot file: $boot_file"
    log "vendor_boot file: $vendor_file"

    wait_for_adb || { echo "ADB not available." >&2; pause; return 1; }
    log "adb reboot bootloader"
    adb_ reboot bootloader || true
    wait_for_fastboot || { echo "Fastboot not found." >&2; pause; return 1; }
    check_bootloader_unlocked || { pause; return 1; }

    local slot
    slot=$(get_current_slot)
    log "Target slot: $slot"
    local c
    read -rp "$(tf FlashToSlot "$slot") " c
    if [[ "$c" =~ ^[Yy]$ ]]; then
        fb_flash flash "boot_$slot"        "$boot_file"   || { pause; return 1; }
        fb_flash flash "vendor_boot_$slot" "$vendor_file" || { pause; return 1; }
        [ "$IS_AB_DEVICE" = "yes" ] || fb erase cache || true
        log "GKI kernels flashed OK"
    fi
    pause
}

# ==============================================================================
# Emergency restore
# ==============================================================================
emergency_slot_fix() {
    clear
    log "=== Restore-EmergencySlots ==="
    local b="" v=""
    interactive_file_select "boot*.img" "$(t SelectStableBoot)" || { pause; return 1; }
    b="$SELECTED_FILE"
    interactive_file_select "vendor_boot*.img" "$(t SelectStableVb)" || { pause; return 1; }
    v="$SELECTED_FILE"
    log "boot: $b"
    log "vendor_boot: $v"

    wait_for_fastboot || { echo "No fastboot." >&2; pause; return 1; }
    check_bootloader_unlocked || { pause; return 1; }

    log "Writing to both slots"
    fb_flash flash boot_a        "$b" || { pause; return 1; }
    fb_flash flash vendor_boot_a "$v" || { pause; return 1; }
    fb_flash flash boot_b        "$b" || { pause; return 1; }
    fb_flash flash vendor_boot_b "$v" || { pause; return 1; }
    fb set_active a || true
    log "Dual-slot restore OK"
    fb reboot
    exit 0
}

# ==============================================================================
# Menus — set global MENU_CHOICE (avoids $( ) capture of clear/escape codes)
# ==============================================================================
