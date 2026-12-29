# ==============================================================================
# Image helpers
# ==============================================================================
function Get-ImageSize([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return 0 }
    try {
        $fs = [IO.File]::OpenRead($Path)
        try {
            $magic = New-Object byte[] 4
            [void]$fs.Read($magic, 0, 4)
            $m = [BitConverter]::ToString($magic).Replace('-','').ToLower()
            if ($m -eq '3aff26ed') {
                $fs.Position = 0
                $h = New-Object byte[] 28
                [void]$fs.Read($h, 0, 28)
                $bs = [BitConverter]::ToUInt32($h, 12)
                $tb = [BitConverter]::ToUInt32($h, 16)
                return [UInt64]$bs * [UInt64]$tb
            }
            return (Get-Item -LiteralPath $Path).Length
        } finally { $fs.Close(); $fs.Dispose() }
    } catch { LogErr "Get-ImageSize: $_"; return 0 }
}

function Test-SparseIntegrity([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return 'missing' }
    try {
        $fs = [IO.File]::OpenRead($Path)
        try {
            $magic = New-Object byte[] 4
            [void]$fs.Read($magic, 0, 4)
            $m = [BitConverter]::ToString($magic).Replace('-','').ToLower()
            if ($m -ne '3aff26ed') { return 'raw' }
            $fs.Position = 0
            $h = New-Object byte[] 28
            [void]$fs.Read($h, 0, 28)
            $bs = [BitConverter]::ToUInt32($h, 12)
            $tb = [BitConverter]::ToUInt32($h, 16)
            $expected = [UInt64]$bs * [UInt64]$tb
            $actual = (Get-Item -LiteralPath $Path).Length
            $min = [UInt64]($expected / 4)
            if ($actual -lt $min) { return "suspect:${actual}:${expected}" }
            return 'ok'
        } finally { $fs.Close(); $fs.Dispose() }
    } catch { LogErr "Test-SparseIntegrity: $_"; return 'error' }
}

function Get-PartitionSize([UInt64]$RawBytes) {
    if ($RawBytes -eq 0) { return 0 }
    $align = [UInt64]4096
    $margin = [UInt64]$Script:MARGIN_MB * 1MB
    $rem = [UInt64]0
    $div = [Math]::DivRem($RawBytes, $align, [ref]$rem)
    $aligned = [UInt64]$div * $align
    if ($rem -gt 0) { $aligned += $align }
    return [UInt64]$aligned + $margin
}

function Invoke-VerifySha256([string]$Path, [string]$Hash) {
    $hashSrc = if ($Hash -eq 'file') { 'file' } elseif ($Hash) { 'inline' } else { 'none' }
    Log "Verify SHA256: Path=$Path HashSource=$hashSrc"
    if (-not (Test-Path -LiteralPath $Path)) { LogErr "Image not found: $Path"; return 'missing_img' }
    $want = $null
    if ($Hash -and $Hash.Trim() -match '(?i)\b([a-f0-9]{64})\b') {
        $want = $Matches[1].ToLower()
    } else {
        $shaFile = "${Path}.sha256"
        if (Test-Path -LiteralPath $shaFile) {
            if ((Get-Item -LiteralPath $shaFile).Length -gt 4096) { LogWarn '.sha256 file too large'; return 'error_file_too_large' }
            try {
                $c = [IO.File]::ReadAllText($shaFile).Trim()
                if ($c -match '(?i)\b([a-f0-9]{64})\b') { $want = $Matches[1].ToLower() }
            } catch { LogWarn "Cannot read .sha256: $_" }
        }
    }
    if (-not $want) { LogWarn 'No SHA256 hash available'; return 'missing' }
    try {
        $stream = [IO.File]::OpenRead($Path)
        try {
            $sha = [System.Security.Cryptography.SHA256]::Create()
            try {
                $bytes = $sha.ComputeHash($stream)
                $got = [BitConverter]::ToString($bytes).Replace('-','').ToLower()
            } finally { $sha.Dispose() }
        } finally { $stream.Close(); $stream.Dispose() }
        if ($got -eq $want) { Log "SHA256 OK ($got)"; return 'ok' }
        LogErr "SHA256 mismatch: want=$want got=$got"
        return "mismatch:$got"
    } catch { LogErr "SHA256 compute error: $_"; return 'error' }
}

# ==============================================================================
# Select images
# ==============================================================================
function Select-SystemImage {
    $excludePatterns = @('vbmeta','^boot','init_boot','vendor','recovery','super','dtbo','userdata','metadata','system_dlkm')
    $all = @()
    foreach ($ext in @('*.img','*.img.xz','*.img.gz','*.img.zst')) {
        $all += @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter $ext -File -ErrorAction SilentlyContinue)
    }
    $sys = @()
    foreach ($f in $all) {
        $skip = $false
        foreach ($p in $excludePatterns) {
            if ($f.Name -match $p) { $skip = $true; break }
        }
        if (-not $skip) { $sys += $f }
    }
    Log "Select-SystemImage: found $($sys.Count) candidate(s)"
    foreach ($f in $sys) { Log "  candidate: $($f.Name)" }
    if ($sys.Count -eq 0) { LogWarn 'No system images found'; Say (T 'NoSystemImg') 'Red'; return $null }

    $sizeWarn = $false
    foreach ($f in $sys) {
        $sizeMB = [Math]::Round($f.Length / 1MB)
        if ($sizeMB -lt 100) {
            LogWarn "Suspicious small image: $($f.Name) ($sizeMB MB)"
            $sizeWarn = $true
        } elseif ($sizeMB -lt 300) {
            LogWarn "Unusually small image: $($f.Name) ($sizeMB MB)"
        }
    }
    if ($sizeWarn) {
        Say (T 'ImgSuspect1') 'Yellow'
        Say (T 'ImgSuspect2') 'Yellow'
        Say (T 'ImgSuspect3') 'Yellow'
        if (-not (Confirm (T 'ContinueAnyway'))) { Log 'Aborted due to size check'; return $null }
    }

    if ($sys.Count -eq 1) {
        Log "Auto-selected: $($sys[0].Name)"
        Say "$(T 'FoundImg'): $($sys[0].Name)" 'Green'
        return $sys[0].FullName
    }
    Say (T 'ChooseImg') 'Cyan'
    for ($i = 0; $i -lt $sys.Count; $i++) {
        $sizeMB = [Math]::Round($sys[$i].Length / 1MB)
        $mark = " [$sizeMB MB]"
        if ($sizeMB -lt 100) { $mark = " [$sizeMB MB] SUSPICIOUS" }
        elseif ($sizeMB -lt 300) { $mark = " [$sizeMB MB] small" }
        Write-Host ("   {0}) {1}{2}" -f ($i+1), $sys[$i].Name, $mark)
    }
    while ($true) {
        $r = Read-Host -Prompt (T 'Input')
        if ($r -eq '0') { Log 'Image selection cancelled'; Say (T 'Cancel') 'Yellow'; return $null }
        $n = 0
        if ([int]::TryParse($r, [ref]$n) -and $n -ge 1 -and $n -le $sys.Count) {
            Log "User selected image: $($sys[$n-1].Name)"
            return $sys[$n-1].FullName
        }
        Say (T 'InvalidChoice') 'Yellow'
    }
}

function Select-BootImage {
    param([string]$Mask, [string]$Prompt)
    $files = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter $Mask -File -ErrorAction SilentlyContinue)
    if ($files.Count -eq 0) { LogErr "No files matching $Mask"; Say "No files matching $Mask" 'Red'; return $null }
    if ($files.Count -eq 1) { Log "Auto-selected: $($files[0].Name)"; Say "Found: $($files[0].Name)" 'Green'; return $files[0].FullName }
    Say $Prompt 'Cyan'
    for ($i = 0; $i -lt $files.Count; $i++) { Write-Host ("   {0}) {1}" -f ($i+1), $files[$i].Name) }
    while ($true) {
        $r = Read-Host -Prompt (T 'Input')
        if ($r -eq '0') { return $null }
        $n = 0
        if ([int]::TryParse($r, [ref]$n) -and $n -ge 1 -and $n -le $files.Count) {
            Log "User selected: $($files[$n-1].Name)"
            return $files[$n-1].FullName
        }
        Say (T 'InvalidChoice') 'Yellow'
    }
}

function Resolve-SystemImage([string]$Path) {
    $lower = $Path.ToLower()
    foreach ($spec in @(
        @{ Ext = '\.img\.xz$';  Suffix = 3; Kind = '.xz';  Name = 'xz' },
        @{ Ext = '\.img\.gz$';  Suffix = 3; Kind = '.gz';  Name = 'gz' },
        @{ Ext = '\.img\.zst$'; Suffix = 4; Kind = '.zst'; Name = 'zst' }
    )) {
        if ($lower -match $spec.Ext) {
            if (-not $Script:SEVENZIP) {
                LogErr (T 'Need7Zip' -f $spec.Kind)
                Say ((T 'Need7Zip') -f $spec.Kind) 'Red'
                return $null
            }
            $out = $Path.Substring(0, $Path.Length - $spec.Suffix)
            if (-not (Test-Path -LiteralPath $out)) {
                Log "Unpacking $($spec.Kind): $Path -> $out"
                Say ((T 'Unpacking') -f $Path, $out) 'Cyan'
                $destDir = Split-Path -LiteralPath $Path -Parent
                & $Script:SEVENZIP x -y -bso0 -bsp1 "-o$destDir" $Path > $null
                if ($LASTEXITCODE -ne 0) {
                    LogErr ((T 'UnpackFailed') -f $spec.Kind)
                    Say ((T 'UnpackFailed') -f $spec.Kind) 'Red'
                    return $null
                }
            }
            return $out
        }
    }
    return $Path
}

# ==============================================================================
# SHA256 verification of the system image (standalone).
# Runs BEFORE any partition is touched; vbmeta is flashed only after this
# passes and the user confirms the rebuild.
# ==============================================================================
function Invoke-VerifyImageSha([string]$Path) {
    if ($Script:IMG_SHA_DONE) { Log 'SHA256 already verified this session, skipping'; return $true }
    Say '--------------------------------------------------------' 'Cyan'
    Say (T 'ShaHeader') 'Cyan'
    $userHash = ''
    if (Test-Path -LiteralPath "${Path}.sha256") {
        Log 'Found .sha256 file'
        Say (T 'ShaFileFound') 'Green'
        $userHash = 'file'
    } else {
        Say (T 'ShaPrompt') 'Gray'
        $userHash = Read-Host -Prompt (T 'ShaPromptShort')
        Log "SHA256 input: $(if ($userHash) { 'provided' } else { 'skipped' })"
    }
    if ($userHash) {
        $res = Invoke-VerifySha256 $Path $userHash
        if ($res -match '^mismatch:') {
            LogErr "SHA256 mismatch: $res"
            Say (T 'Error') 'Red'
            Say ((T 'ShaMismatch') -f $res) 'Red'
            if (-not (Confirm (T 'ShaRiskPrompt'))) { return $false }
        } elseif ($res -eq 'ok') { Say (T 'ShaOk') 'Green' }
        elseif ($res -eq 'missing') { Say (T 'ShaSkipNoHash') 'Yellow' }
        elseif ($res -eq 'error_file_too_large') { Say (T 'ShaSkipTooBig') 'Yellow' }
        elseif ($res -eq 'error') { Say (T 'ShaSkipErr') 'Yellow' }
    } else { Say (T 'ShaSkipUser') 'Yellow' }
    Say '--------------------------------------------------------' 'Cyan'
    $Script:IMG_SHA_DONE = $true
    return $true
}

