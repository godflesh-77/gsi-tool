get_image_size() {
    local img="$1"
    [ -f "$img" ] || { echo 0; return 1; }
    local magic
    magic=$(od -An -tx1 -N4 "$img" 2>/dev/null | tr -d ' \n')
    if [ "$magic" = "3aff26ed" ]; then
        local bs tb
        bs=$(od -An -tu4 -j12 -N4 "$img" 2>/dev/null | tr -d ' ')
        tb=$(od -An -tu4 -j16 -N4 "$img" 2>/dev/null | tr -d ' ')
        if [[ "$bs" =~ ^[0-9]+$ ]] && [[ "$tb" =~ ^[0-9]+$ ]]; then
            echo $((bs * tb)); return
        fi
    fi
    stat -c%s "$img"
}

test_sparse_integrity() {
    local img="$1"
    [ -f "$img" ] || { echo missing; return; }
    local magic
    magic=$(od -An -tx1 -N4 "$img" 2>/dev/null | tr -d ' \n')
    [ "$magic" != "3aff26ed" ] && { echo raw; return; }
    local bs tb actual expected min
    bs=$(od -An -tu4 -j12 -N4 "$img" 2>/dev/null | tr -d ' ')
    tb=$(od -An -tu4 -j16 -N4 "$img" 2>/dev/null | tr -d ' ')
    [[ ! "$bs" =~ ^[0-9]+$ ]] && { echo raw; return; }
    [[ ! "$tb" =~ ^[0-9]+$ ]] && { echo raw; return; }
    expected=$((bs * tb)); actual=$(stat -c%s "$img"); min=$((expected / 4))
    if [ "$actual" -lt "$min" ]; then echo "suspect:${actual}:${expected}"; else echo ok; fi
}

calc_partition_size() {
    local raw="$1"
    [[ ! "$raw" =~ ^[0-9]+$ ]] && { echo 0; return; }
    local align=4096 margin=$((MARGIN_MB * 1024 * 1024))
    local aligned=$(( (raw + align - 1) / align * align ))
    echo $((aligned + margin))
}

verify_sha256() {
    local path="$1" hash_arg="$2"
    local src="none"
    [ "$hash_arg" = "file" ] && src=file
    [ -n "$hash_arg" ] && [ "$hash_arg" != "file" ] && src=inline
    log "Verify SHA256: Path=$path HashSource=$src"
    [ -f "$path" ] || { log_err "Image not found: $path"; echo missing_img; return; }
    local want="" got=""
    if [ -n "$hash_arg" ] && [[ "$hash_arg" =~ ([a-fA-F0-9]{64}) ]]; then
        want=$(echo "${BASH_REMATCH[1]}" | tr 'A-F' 'a-f')
    elif [ -f "${path}.sha256" ]; then
        local sz
        sz=$(stat -c%s "${path}.sha256")
        if [ "$sz" -gt 4096 ]; then log_warn ".sha256 too large"; echo error_file_too_large; return; fi
        local content
        content=$(tr -d '\r\n ' < "${path}.sha256" 2>/dev/null)
        if [[ "$content" =~ ([a-fA-F0-9]{64}) ]]; then
            want=$(echo "${BASH_REMATCH[1]}" | tr 'A-F' 'a-f')
        fi
    fi
    if [ -z "$want" ]; then log_warn "No SHA256 hash available"; echo missing; return; fi
    if command -v pv >/dev/null 2>&1 && [ -t 1 ]; then
        got=$(pv -N "SHA256" "$path" 2>/dev/null | sha256sum | awk '{print $1}')
    else
        got=$(sha256sum "$path" | awk '{print $1}')
    fi
    got=$(echo "$got" | tr 'A-F' 'a-f')
    if [ "$got" = "$want" ]; then
        log "SHA256 OK ($got)"; echo ok
    else
        log_err "SHA256 mismatch: want=$want got=$got"
        echo "mismatch:$got"
    fi
}

# ==============================================================================
# Interactive file select (glob) — uses global SELECTED_FILE
# ==============================================================================
interactive_file_select() {
    local mask="$1"
    local prompt="$2"
    local old; old=$(shopt -p nullglob 2>/dev/null)
    shopt -s nullglob
    local files=($mask)
    [ ${#files[@]} -eq 0 ] && { eval "$old"; return 1; }
    if [ ${#files[@]} -eq 1 ]; then
        SELECTED_FILE="${files[0]}"
        log "Auto-selected: $SELECTED_FILE"
        echo "Found: $SELECTED_FILE" >&2
        eval "$old"; return 0
    fi
    echo "$prompt" >&2
    local c=1
    for f in "${files[@]}"; do echo "   $c) $f" >&2; c=$((c+1)); done
    local choice
    while true; do
        read -rp "$(t Input)" choice
        choice=$(sanitize_choice "$choice")
        [ "$choice" = "0" ] && { eval "$old"; return 1; }
        if [ -n "$choice" ] && [ "$choice" -ge 1 ] && [ "$choice" -le ${#files[@]} ]; then
            SELECTED_FILE="${files[$((choice-1))]}"
            log "Selected: $SELECTED_FILE"
            eval "$old"; return 0
        fi
        echo "$(t InvalidChoice)" >&2
    done
}

# ==============================================================================
# Select system image
# ==============================================================================
select_system_image() {
    local all=()
    shopt -s nullglob
    all=(*.img *.img.xz *.img.gz *.img.zst)
    shopt -u nullglob
    local sys=()
    for f in "${all[@]}"; do
        case "$f" in
            vbmeta*|boot*|init_boot*|vendor*|recovery*|super*|dtbo*|userdata*|metadata*|system_dlkm*) continue ;;
        esac
        [ -f "$f" ] && sys+=("$f")
    done
    log "Select-SystemImage: found ${#sys[@]} candidate(s)"
    for f in "${sys[@]}"; do log "  candidate: $f"; done
    if [ ${#sys[@]} -eq 0 ]; then
        log_warn "No system images found"
        echo "$(t NoSystemImg)" >&2
        return 1
    fi

    local size_warn=0
    for f in "${sys[@]}"; do
        local fsz fmb
        fsz=$(stat -c%s "$f" 2>/dev/null || echo 0)
        fmb=$((fsz / 1024 / 1024))
        if [ "$fmb" -lt 100 ]; then
            log_warn "Suspicious small image: $f ($fmb MB) — not a valid GSI?"
            size_warn=1
        elif [ "$fmb" -lt 300 ]; then
            log_warn "Unusually small image: $f ($fmb MB) — typical GSI is 600 MB - 4 GB"
        fi
    done
    if [ $size_warn -eq 1 ]; then
        echo "$(t ImgSuspect1)" >&2
        echo "$(t ImgSuspect2)" >&2
        echo "$(t ImgSuspect3)" >&2
        confirm "$(t ContinueAnyway)" || { log "Aborted due to size check"; return 1; }
    fi

    if [ ${#sys[@]} -eq 1 ]; then
        log "Auto-selected: ${sys[0]}"
        echo "$(t FoundImg): ${sys[0]}" >&2
        echo "${sys[0]}"; return 0
    fi
    echo "$(t ChooseImg)" >&2
    local i=1
    for f in "${sys[@]}"; do
        local fsz fmb
        fsz=$(stat -c%s "$f" 2>/dev/null || echo 0)
        fmb=$((fsz / 1024 / 1024))
        local mark=" [${fmb} MB]"
        [ "$fmb" -lt 100 ] && mark=" [${fmb} MB] SUSPICIOUS"
        [ "$fmb" -ge 100 ] && [ "$fmb" -lt 300 ] && mark=" [${fmb} MB] small"
        echo "   $i) $f$mark" >&2
        i=$((i+1))
    done
    local choice
    while true; do
        read -rp "$(t Input)" choice
        choice=$(sanitize_choice "$choice")
        if [ "$choice" = "0" ]; then log "cancelled"; return 1; fi
        if [ -n "$choice" ] && [ "$choice" -ge 1 ] && [ "$choice" -le ${#sys[@]} ]; then
            log "User selected: ${sys[$((choice-1))]}"
            echo "${sys[$((choice-1))]}"; return 0
        fi
        echo "$(t InvalidChoice)" >&2
    done
}

# ==============================================================================
# Resolve system image (decompress .xz/.gz/.zst) with pv progress
# ==============================================================================
resolve_system_image() {
    local img="$1"
    local out
    case "$img" in
        *.img.xz)
            if ! command -v unxz >/dev/null 2>&1; then
                log_err "unxz not found"
                tf Need7Zip ".xz (unxz)" >&2
                return 1
            fi
            out="${img%.xz}"
            if [ ! -f "$out" ]; then
                log "Unpacking .xz: $img -> $out"
                tf Unpacking "$img" "$out" >&2
                if ! timeout "$UNPACK_TIMEOUT" bash -c "$(declare -f decompress_with_progress); decompress_with_progress \"\$1\" \"\$2\" unxz -T0 -c" _ "$img" "$out"; then
                    log_err "unxz failed"
                    tf UnpackFailed ".xz" >&2
                    return 1
                fi
            fi
            echo "$out" ;;
        *.img.gz)
            if ! command -v gunzip >/dev/null 2>&1; then
                log_err "gunzip not found"
                tf Need7Zip ".gz (gunzip)" >&2
                return 1
            fi
            out="${img%.gz}"
            if [ ! -f "$out" ]; then
                log "Unpacking .gz: $img -> $out"
                tf Unpacking "$img" "$out" >&2
                if ! timeout "$UNPACK_TIMEOUT" bash -c "$(declare -f decompress_with_progress); decompress_with_progress \"\$1\" \"\$2\" gunzip -c" _ "$img" "$out"; then
                    log_err "gunzip failed"
                    tf UnpackFailed ".gz" >&2
                    return 1
                fi
            fi
            echo "$out" ;;
        *.img.zst)
            if ! command -v zstd >/dev/null 2>&1; then
                log_err "zstd not found"
                tf Need7Zip ".zst (zstd)" >&2
                return 1
            fi
            out="${img%.zst}"
            if [ ! -f "$out" ]; then
                log "Unpacking .zst: $img -> $out"
                tf Unpacking "$img" "$out" >&2
                if ! timeout "$UNPACK_TIMEOUT" bash -c "$(declare -f decompress_with_progress); decompress_with_progress \"\$1\" \"\$2\" zstd -d -c" _ "$img" "$out"; then
                    log_err "zstd failed"
                    tf UnpackFailed ".zst" >&2
                    return 1
                fi
            fi
            echo "$out" ;;
        *) echo "$img" ;;
    esac
}

# ==============================================================================
# SHA256 verification of the system image (standalone, runs BEFORE any
# partition is touched — vbmeta is flashed only after this passes).
# ==============================================================================
verify_image_sha() {
    if [ "$IMG_SHA_DONE" = "1" ]; then
        log "SHA256 already verified this session, skipping"
        return 0
    fi
    echo "--------------------------------------------------------" >&2
    echo "$(t ShaHeader)" >&2
    local user_hash=""
    if [ -f "${SYSTEM_IMG}.sha256" ]; then
        echo "$(t ShaFileFound)" >&2
        log "Found .sha256 file"
        user_hash="file"
    else
        echo "$(t ShaPrompt)" >&2
        read -rp "$(t ShaPromptShort): " user_hash
        log "SHA256 input: $( [ -n "$user_hash" ] && echo provided || echo skipped )"
    fi
    if [ -n "$user_hash" ]; then
        local res
        res=$(verify_sha256 "$SYSTEM_IMG" "$user_hash")
        case "$res" in
            mismatch:*)
                log_err "SHA256 mismatch: $res"
                echo "$(t Error): $(tf ShaMismatch "$res")" >&2
                confirm "$(t ShaRiskPrompt)" || return 1 ;;
            ok)                   echo "$(t ShaOk)" >&2 ;;
            missing)              echo "$(t ShaSkipNoHash)" >&2 ;;
            error_file_too_large) echo "$(t ShaSkipTooBig)" >&2 ;;
            error)                echo "$(t ShaSkipErr)" >&2 ;;
        esac
    else
        echo "$(t ShaSkipUser)" >&2
    fi
    echo "--------------------------------------------------------" >&2
    IMG_SHA_DONE=1
    return 0
}

# ==============================================================================
# vbmeta (two stages):
#   prepare_vbmeta — runs FIRST: checks file, warns, asks. No flashing.
#   flash_vbmeta   — runs AFTER SHA256 verification and user confirmation.
# vbmeta is a physical partition and can only be flashed from the bootloader
# (not fastbootd), so it is flashed inside free_super_space before the
# fastbootd reboot.
# ==============================================================================
VBMETA_PENDING=0
IMG_SHA_DONE=0

