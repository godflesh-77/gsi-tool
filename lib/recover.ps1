# ==============================================================================
# lib/recover.ps1 — Interactive User Data & Apps Restore Module
# ==============================================================================

function Invoke-UserRecover {
    Log "=== START Invoke-UserRecover ==="
    if (-not (Wait-Adb)) { Say (T "UbNoAdb") "Yellow"; return }
function Find-Decompressor {
    foreach ($cmd in @("zstd.exe","zstd")) { $z = Get-Command $cmd -ErrorAction SilentlyContinue; if ($z) { return @{ Type="zstd"; Path=$z.Source } } }
    foreach ($p in @("$PSScriptRoot\..\7z.exe", "$env:ProgramFiles\7-Zip\7z.exe", "${env:ProgramFiles(x86)}\7-Zip\7z.exe")) { if ($p -and (Test-Path $p)) { return @{ Type="7z"; Path=$p } } }
    foreach ($cmd in @("7z.exe","7z")) { $sz = Get-Command $cmd -ErrorAction SilentlyContinue; if ($sz) { return @{ Type="7z"; Path=$sz.Source } } }
    return $null
}

$decomp = Find-Decompressor
if (-not $decomp) { Write-Host (T "UbNoZstd") -ForegroundColor Red; return }

$dirs = @(Get-ChildItem -Directory -Filter "backup_*" | Sort-Object Name | Select-Object -ExpandProperty Name)
if ($dirs.Count -eq 0) { Write-Host (T "UrNoDirs"); return }
if ($dirs.Count -eq 1) {
    $bdir = $dirs[0]; Write-Host ((T "UrSelDir") -f @($bdir))
} else {
    Write-Host (T "UrMultiDir"); Write-Host (T "UbExit")
    for ($i = 0; $i -lt $dirs.Count; $i++) { Write-Host ("{0,3}) {1}" -f ($i+1), $dirs[$i]) }
    while ($true) {
        $dIdx = (Read-Host ((T "UrPDir") -f @($dirs.Count))).Trim()
        if ($dIdx -eq "0") { Write-Host (T "UbBye"); return }
        if (-not $dIdx) { $bdir = $dirs[-1]; break }
        if ($dIdx -match "^\d+$" -and [int]$dIdx -ge 1 -and [int]$dIdx -le $dirs.Count) { $bdir = $dirs[[int]$dIdx - 1]; break }
        Write-Host (T "UbBad")
    }
}

$items = [System.Collections.Generic.List[string]]::new()
$types = [System.Collections.Generic.List[string]]::new()
Get-ChildItem -Path $bdir -Filter "*.apk.tar.zst" | Sort-Object Name | ForEach-Object {
    $items.Add(($_.Name -replace "\.apk\.tar\.zst$","")); $types.Add("app")
}
if (Test-Path (Join-Path $bdir "_android_settings.txt")) { $items.Add("[System Settings]"); $types.Add("set") }
if (Test-Path (Join-Path $bdir "_wifi_store.xml")) { $items.Add("[Wi-Fi Networks]"); $types.Add("wifi") }
if ((Test-Path (Join-Path $bdir "_contacts.raw")) -or (Test-Path (Join-Path $bdir "_calls.raw")) -or (Test-Path (Join-Path $bdir "_sms.raw"))) {
    $items.Add("[Contacts, CallLog & SMS]"); $types.Add("call")
}
if (Test-Path (Join-Path $bdir "_adb_modules.tar.zst")) { $items.Add("[Root Modules (/data/adb/modules)]"); $types.Add("mod") }
Get-ChildItem -Path $bdir -Filter "_sdcard_*.tar.zst" | Sort-Object Name | ForEach-Object {
    $fn = $_.Name -replace "^_sdcard_","" -replace "\.tar\.zst$",""
    $items.Add("[/sdcard/$fn]"); $types.Add("fld:$fn")
}

$total = $items.Count
if ($total -eq 0) { Write-Host (T "UbBad"); return }
Write-Host ("-" * 60)
Write-Host ((T "UrItems") -f @($bdir, $total)); Write-Host (T "UbExit")
for ($i = 0; $i -lt $total; $i++) { Write-Host ("{0,3}) {1}" -f ($i+1), $items[$i]) }
Write-Host ("-" * 60)

while ($true) {
    [Console]::Write((T "UrPItem")); [Console]::Out.Flush(); $choice = (Read-Host).Trim()
    if ($choice -eq "0") { Write-Host (T "UbBye"); return }
    if (-not $choice) { Write-Host (T "UbBad"); continue }
    $inc = @{}; $exc = @{}; $ok = $true
    foreach ($tok in ($choice -split "[\s,]+")) {
        switch -Regex ($tok.ToUpper()) {
            "^(ALL|ВСЕ|A|\*)$" { 1..$total | ForEach-Object { $inc[$_] = $true }; break }
            "^-(\d+)-(\d+)$" { $a=[int]$Matches[1]; $b=[int]$Matches[2]; if ($a -le $b) { $a..$b | ForEach-Object { $exc[$_] = $true } } else { $ok=$false }; break }
            "^-(\d+)$" { $exc[[int]$Matches[1]] = $true; break }
            "^(\d+)-(\d+)$" { $a=[int]$Matches[1]; $b=[int]$Matches[2]; if ($a -le $b) { $a..$b | Where-Object { $_ -ge 1 -and $_ -le $total } | ForEach-Object { $inc[$_] = $true } } else { $ok=$false }; break }
            "^(\d+)$" { $n=[int]$Matches[1]; if ($n -ge 1 -and $n -le $total) { $inc[$n] = $true } else { $ok=$false }; break }
            default { $ok=$false }
        }
    }
    $selIdx = @()
    if ($ok) { for ($i = 1; $i -le $total; $i++) { if ($inc.ContainsKey($i) -and -not $exc.ContainsKey($i)) { $selIdx += ($i - 1) } } }
    if ($ok -and $selIdx.Count -gt 0) { break }
    Write-Host (T "UbBad")
}

if (((_Ub-Adb @("shell","su -c id") 2>$null) -join "") -notmatch "uid=0") { Write-Host (T "UbNoRoot") -ForegroundColor Red; return }

function Expand-TarZstToTar([string]$ZstFile, [string]$TarFile) {
    if ($decomp.Type -eq "zstd") {
        & $decomp.Path -dc -f $ZstFile -o $TarFile | Out-Null
    } else {
        $p = New-Object System.Diagnostics.Process
        $p.StartInfo.FileName = $decomp.Path
        $p.StartInfo.Arguments = "x -so `"$ZstFile`""
        $p.StartInfo.UseShellExecute = $false
        $p.StartInfo.RedirectStandardOutput = $true
        $null = $p.Start()
        $fs = [System.IO.File]::Create($TarFile)
        $p.StandardOutput.BaseStream.CopyTo($fs)
        $fs.Close(); $p.WaitForExit()
    }
}

$sw = [System.Diagnostics.Stopwatch]::StartNew()
$cur = 0
foreach ($idx in $selIdx) {
    $cur++; $name = $items[$idx]; $tp = $types[$idx]
    Log ((T "UrRest") -f @((Get-Date -Format "HH:mm:ss"), $cur, $selIdx.Count, $name)); Write-Host ((T "UrRest") -f @((Get-Date -Format "HH:mm:ss"), $cur, $selIdx.Count, $name))
    if ($tp -eq "app") {
        $tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("gsi_rec_" + [guid]::NewGuid().ToString("N"))
        New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null
        $tmpTar = "$tmpDir.tar"
        Expand-TarZstToTar (Join-Path $bdir "$name.apk.tar.zst") $tmpTar
        & tar -xf $tmpTar -C $tmpDir 2>$null
        Remove-Item $tmpTar -Force -ErrorAction SilentlyContinue
        $apks = @(Get-ChildItem -Path $tmpDir -Recurse -Filter "*.apk" | Select-Object -ExpandProperty FullName)
        if ($apks.Count -gt 0) {
            _Ub-Adb (@("install-multiple","-g") + $apks) | Out-Null
            $perms = (_Ub-Adb @("shell","dumpsys","package",$name) 2>$null) -join "`n"
            foreach ($op in @("MANAGE_EXTERNAL_STORAGE","SYSTEM_ALERT_WINDOW","WRITE_SETTINGS","REQUEST_INSTALL_PACKAGES")) {
                if ($perms -match $op) { _Ub-Adb @("shell","su -c `"appops set $name $op allow`"") | Out-Null }
            }
        }
        Remove-Item $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
        if (Test-Path (Join-Path $bdir "$name.data.tar.zst")) {
            _Ub-Adb @("shell","am","force-stop",$name) | Out-Null
            $dumpLine = (_Ub-Adb @("shell","dumpsys package $name | grep -E `"appId=|userId=`" | head -n1") 2>$null) -join ""
            $uid = if ($dumpLine -match "(?:appId|userId)=(\d+)") { $Matches[1] } else { "" }
            if (-not $uid) { $uid = ((_Ub-Adb @("shell","su -c `"stat -c %u /data/data/$name`"") 2>$null) -join "").Trim() }
            if ($uid -match "^\d+$") {
                $tt = Join-Path ([System.IO.Path]::GetTempPath()) ("r_d_" + [guid]::NewGuid().ToString("N") + ".tar")
                Expand-TarZstToTar (Join-Path $bdir "$name.data.tar.zst") $tt
                _Ub-Adb @("push",$tt,"/data/local/tmp/r_d.tar") | Out-Null
                Remove-Item $tt -Force -ErrorAction SilentlyContinue
                _Ub-Adb @("shell","su -c `"rm -rf /data/data/$name/* && tar -xf /data/local/tmp/r_d.tar -C /data/data && chown -R ${uid}:${uid} /data/data/$name && restorecon -RF /data/data/$name && rm -f /data/local/tmp/r_d.tar`"") | Out-Null
            }
        }
        if (Test-Path (Join-Path $bdir "$name.extdata.tar.zst")) {
            $te = Join-Path ([System.IO.Path]::GetTempPath()) ("r_e_" + [guid]::NewGuid().ToString("N") + ".tar")
            Expand-TarZstToTar (Join-Path $bdir "$name.extdata.tar.zst") $te
            _Ub-Adb @("push",$te,"/data/local/tmp/r_e.tar") | Out-Null
            Remove-Item $te -Force -ErrorAction SilentlyContinue
            _Ub-Adb @("shell","su -c `"rm -rf /sdcard/Android/data/$name && tar -xf /data/local/tmp/r_e.tar -C /sdcard/Android/data && rm -f /data/local/tmp/r_e.tar`"") | Out-Null
        }
    }
    elseif ($tp -eq "set") {
        foreach ($line in (Get-Content (Join-Path $bdir "_android_settings.txt") -Encoding UTF8)) {
            if ($line -match "^([^:]+):([^=]+)=(.*)$") {
                $ns = $Matches[1]; $k = $Matches[2]; $v = $Matches[3]
                if ($k -match "^(android_id|bluetooth_address|device_name|boot_count)$") { continue }
                _Ub-Adb @("shell","settings put $ns `"$k`" `"$v`"") 2>$null | Out-Null
            }
        }
    } elseif ($tp -eq "wifi") {
        _Ub-Adb @("push",(Join-Path $bdir "_wifi_store.xml"),"/data/local/tmp/w.xml") | Out-Null
        _Ub-Adb @("shell","su -c `"cmd wifi set-wifi-enabled disabled; D=/data/misc/apexdata/com.android.wifi; [ ! -d `$D ] && D=/data/misc/wifi; cp /data/local/tmp/w.xml `$D/WifiConfigStore.xml && chown system:system `$D/WifiConfigStore.xml && chmod 600 `$D/WifiConfigStore.xml && restorecon `$D/WifiConfigStore.xml && rm -f /data/local/tmp/w.xml; cmd wifi set-wifi-enabled enabled`"") | Out-Null
    } elseif ($tp -eq "call") {
        function Insert-RawRows([string]$Uri, [string]$Fn, [hashtable]$Fields) {
            if (-not (Test-Path $Fn)) { return }
            $txt = Get-Content $Fn -Raw -Encoding UTF8
            foreach ($row in ($txt -split "Row: " | Select-Object -Skip 1)) {
                $binds = @()
                foreach ($k in $Fields.Keys) {
                    if ($row -match "(?s)$k=(.*?)(?:, [a-z_]+=|$)") {
                        $val = $Matches[1].Trim()
                        if ($val -and $val -ne "NULL") {
                            $esc = $val -replace "`"","\`""
                            $binds += "--bind ${k}:$($Fields[$k]):`"$esc`""
                        }
                    }
                }
                if ($binds.Count -gt 0) { _Ub-Adb @("shell","su -c `"content insert --uri $Uri $($binds -join `" `")`"") | Out-Null }
            }
        }
        if (Test-Path (Join-Path $bdir "_contacts.raw")) {
            $ctxt = Get-Content (Join-Path $bdir "_contacts.raw") -Raw -Encoding UTF8
            $groups = @{}
            $allowed = @("vnd.android.cursor.item/name","vnd.android.cursor.item/phone_v2","vnd.android.cursor.item/email_v2","vnd.android.cursor.item/note")
            foreach ($row in ($ctxt -split "Row: " | Select-Object -Skip 1)) {
                if ($row -match "raw_contact_id=(\d+)") {
                    $cid = $Matches[1]
                    $mt = if ($row -match "mimetype=([\(^,
\)n]+)") { $Matches[1].Trim() } else { "" }
                    $d1 = if ($row -match "(?s)data1=(.*?)(?:, data2=|$)") { $Matches[1].Trim() } else { "" }
                    $d2 = if ($row -match "(?s)data2=(.*)$") { $Matches[1].Trim() } else { "NULL" }
                    if ($d1 -and $d1 -ne "NULL" -and ($allowed -contains $mt)) {
                        if (-not $groups.ContainsKey($cid)) { $groups[$cid] = @() }
                        $groups[$cid] += ,@($mt, $d1, $d2)
                    }
                }
            }
            foreach ($g in $groups.Values) {
                $out = (_Ub-Adb @("shell","su -c `"content insert --uri content://com.android.contacts/raw_contacts --bind account_type:s: --bind account_name:s:`"") 2>$null) -join ""
                if ($out -match "/raw_contacts/(\d+)") {
                    $nid = $Matches[1]
                    foreach ($it in $g) {
                        $e1 = $it[1] -replace "`"","\`""
                        $v2 = $it[2] -replace [char]34, ([string][char]92 + [char]34); $d2a = if ($it[2] -ne "NULL") { "--bind data2:s:" + [char]34 + $v2 + [char]34 } else { "" }
                        _Ub-Adb @("shell","su -c `"content insert --uri content://com.android.contacts/data --bind raw_contact_id:i:$nid --bind mimetype:s:$($it[0]) --bind data1:s:`"$e1`" $d2a`"") | Out-Null
                    }
                }
            }
        }
        Insert-RawRows "content://call_log/calls" (Join-Path $bdir "_calls.raw") @{number="s";date="l";duration="l";type="i";name="s"}
        Insert-RawRows "content://sms" (Join-Path $bdir "_sms.raw") @{address="s";date="l";type="i";body="s";read="i"}
    } elseif ($tp -eq "mod") {
        $tm = Join-Path ([System.IO.Path]::GetTempPath()) ("r_m_" + [guid]::NewGuid().ToString("N") + ".tar")
        Expand-TarZstToTar (Join-Path $bdir "_adb_modules.tar.zst") $tm
        _Ub-Adb @("push",$tm,"/data/local/tmp/r_m.tar") | Out-Null
        Remove-Item $tm -Force -ErrorAction SilentlyContinue
        _Ub-Adb @("shell","su -c `"mkdir -p /data/adb/modules && tar -xf /data/local/tmp/r_m.tar -C /data/adb && chmod -R 755 /data/adb/modules/*/*.sh 2>/dev/null; restorecon -RF /data/adb/modules && rm -f /data/local/tmp/r_m.tar`"") | Out-Null
    } elseif ($tp -like "fld:*") {
        $fld = $tp.Substring(4)
        $tf = Join-Path ([System.IO.Path]::GetTempPath()) ("r_f_" + [guid]::NewGuid().ToString("N") + ".tar")
        Expand-TarZstToTar (Join-Path $bdir "_sdcard_$fld.tar.zst") $tf
        _Ub-Adb @("push",$tf,"/data/local/tmp/r_f.tar") | Out-Null
        Remove-Item $tf -Force -ErrorAction SilentlyContinue
        _Ub-Adb @("shell","su -c `"tar -xf /data/local/tmp/r_f.tar -C /sdcard && rm -f /data/local/tmp/r_f.tar`"") | Out-Null
    }
}
$sw.Stop()
Write-Host ("-" * 60)
Log ((T "UrDone") -f @((Get-Date -Format "HH:mm:ss"), (_Ub-Dur $sw.Elapsed.TotalSeconds))); Write-Host ((T "UrDone") -f @((Get-Date -Format "HH:mm:ss"), (_Ub-Dur $sw.Elapsed.TotalSeconds)))

    Log "=== END Invoke-UserRecover ==="
}