# ==============================================================================
# lib/backup.ps1 — Interactive User Data & Apps Backup Module
# ==============================================================================

function _Ub-Adb([string[]]$a) { if ($Script:Serial) { & $Script:ADB_PATH -s $Script:Serial @a } else { & $Script:ADB_PATH @a } }
function _Ub-Dur([int]$s) { "{0}m {1:D2}s" -f [math]::Floor($s/60), ($s%60) }
function _Ub-Sz([long]$b) {
    if ($b -ge 1GB) { "{0:N2} GiB" -f ($b/1GB) } elseif ($b -ge 1MB) { "{0:N2} MiB" -f ($b/1MB) }
    elseif ($b -ge 1KB) { "{0:N2} KiB" -f ($b/1KB) } else { "$b B" }
}

function _Ub-Out([string]$m) { Write-Host $m; LogRaw "$m" }
function _Ub-Read([string]$p) { [Console]::Write($p); $ans = (Read-Host).Trim(); LogRaw "[INPUT] $p -> $ans"; return $ans }
function Invoke-UserBackup {
    Log "=== START Invoke-UserBackup ==="
function Find-Compressor {
    foreach ($cmd in @("zstd.exe","zstd")) { $z = Get-Command $cmd -ErrorAction SilentlyContinue; if ($z) { return @{ Type="zstd"; Path=$z.Source } } }
    foreach ($p in @("$PSScriptRoot\..\7z.exe", "$env:ProgramFiles\7-Zip\7z.exe", "${env:ProgramFiles(x86)}\7-Zip\7z.exe")) { if ($p -and (Test-Path $p)) { return @{ Type="7z"; Path=$p } } }
    foreach ($cmd in @("7z.exe","7z")) { $sz = Get-Command $cmd -ErrorAction SilentlyContinue; if ($sz) { return @{ Type="7z"; Path=$sz.Source } } }
    return $null
}

$comp = Find-Compressor
if (-not $comp) { _Ub-Out (T "UbNoZstd") -ForegroundColor Red; return }

$st = ""
for ($w = 0; $w -lt 15; $w++) {
    $st = ((_Ub-Adb @("get-state") 2>$null) -join "").Trim()
    if ($st -eq "device") { break }
    Start-Sleep -Seconds 1
}
if ($st -ne "device") { _Ub-Out (T "UbNoAdb"); return }

$st = ""
for ($w = 0; $w -lt 15; $w++) {
    $st = ((_Ub-Adb @("get-state") 2>$null) -join "").Trim()
    if ($st -eq "device") { break }
    Start-Sleep -Seconds 1
}
if ($st -ne "device") { _Ub-Out (T "UbNoAdb"); return }

$pkgs = @(_Ub-Adb @("shell","pm","list","packages","-3") 2>$null | ForEach-Object { ($_ -replace "`r","" -replace "^package:","").Trim() } | Where-Object { $_ } | Sort-Object)
$total = $pkgs.Count
if ($total -eq 0) { _Ub-Out (T "UbNoAdb"); return }
if (((_Ub-Adb @("shell","su -c id") 2>$null) -join "") -notmatch "uid=0") { _Ub-Out (T "UbNoRoot") -ForegroundColor Red; return }

_Ub-Out ((T "UbHead") -f @($total))
Write-Host ("-" * 60)
_Ub-Out (T "UbExit")
for ($i = 0; $i -lt $total; $i++) { Write-Host ("{0,3}) {1}" -f ($i+1), $pkgs[$i]) }
Write-Host ("-" * 60)
_Ub-Out (T "UbFound")

while ($true) {
    [Console]::Write((T "UbPrompt")); [Console]::Out.Flush(); $choice = (Read-Host).Trim()
    if ($choice -eq "0") { _Ub-Out (T "UbBye"); return }
    if (-not $choice) { _Ub-Out (T "UbBad"); continue }
    $inc = @{}; $exc = @{}; $doS=$false; $doW=$false; $doC=$false; $doM=$false; $doF=$false; $ok=$true
    foreach ($tok in ($choice -split "[\s,]+")) {
        switch -Regex ($tok.ToUpper()) {
            "^(ALL|ВСЕ|A|\*)$" { 1..$total | ForEach-Object { $inc[$_] = $true }; break }
            "^S$" { $doS=$true; break } "^W$" { $doW=$true; break } "^C$" { $doC=$true; break }
            "^M$" { $doM=$true; break } "^F$" { $doF=$true; break }
            "^-(\d+)-(\d+)$" {
                $a=[int]$Matches[1]; $b=[int]$Matches[2]
                if ($a -le $b) { $a..$b | ForEach-Object { $exc[$_] = $true } } else { $ok=$false }; break
            }
            "^-(\d+)$" { $exc[[int]$Matches[1]] = $true; break }
            "^(\d+)-(\d+)$" {
                $a=[int]$Matches[1]; $b=[int]$Matches[2]
                if ($a -le $b) { $a..$b | Where-Object { $_ -ge 1 -and $_ -le $total } | ForEach-Object { $inc[$_] = $true } } else { $ok=$false }; break
            }
            "^(\d+)$" {
                $n=[int]$Matches[1]
                if ($n -ge 1 -and $n -le $total) { $inc[$n] = $true } else { $ok=$false }; break
            }
            default { $ok=$false }
        }
    }
    $selPkgs = @()
    if ($ok) {
        for ($i = 1; $i -le $total; $i++) {
            if ($inc.ContainsKey($i) -and -not $exc.ContainsKey($i)) { $selPkgs += $pkgs[$i-1] }
        }
    }
    if ($ok -and ($selPkgs.Count -gt 0 -or $doS -or $doW -or $doC -or $doM -or $doF)) { break }
    _Ub-Out (T "UbBad")
}
$selFolders = @()
if ($doF) {
    $sdDirs = @(_Ub-Adb @("shell","su -c 'ls -1 /sdcard'") 2>$null | ForEach-Object { ($_ -replace "`r","").Trim() } | Where-Object { $_ -and $_ -notmatch "^(Android|Backups|lost\+found|\.thumbnails|\..*)$" } | Sort-Object)
    if ($sdDirs.Count -gt 0) {
        for ($i = 0; $i -lt $sdDirs.Count; $i++) { Write-Host ("  {0,2}) /sdcard/{1}" -f ($i+1), $sdDirs[$i]) }
        $fCh = Read-Host (T "UbFldHead")
        foreach ($tok in ($fCh -split "[\s,]+")) {
            if ($tok -match "^(?i)(ALL|ВСЕ)$") { $selFolders = $sdDirs; break }
            elseif ($tok -match "^\d+$") {
                $n = [int]$tok
                if ($n -ge 1 -and $n -le $sdDirs.Count) { $selFolders += $sdDirs[$n-1] }
            }
        }
    }
}

$extras = @()
if ($doS) { $extras += "S" }; if ($doW) { $extras += "W" }; if ($doC) { $extras += "C" }
if ($doM) { $extras += "M" }; if ($selFolders.Count -gt 0) { $extras += "F($($selFolders.Count))" }
Log ((T "UbSel") -f @($selPkgs.Count, ($(if ($extras.Count) { $extras -join " " } else { "none" })))); Write-Host ((T "UbSel") -f @($selPkgs.Count, ($(if ($extras.Count) { $extras -join " " } else { "none" }))))

$sw = [System.Diagnostics.Stopwatch]::StartNew()
[long]$rawBytes = 0
$bdir = "backup_{0}" -f (Get-Date -Format "yyyy-MM-dd_HH-mm")
New-Item -ItemType Directory -Path $bdir -Force | Out-Null

function Stream-TarZst([string]$RemoteCmd, [string]$OutFile) {
    $pAdb = New-Object System.Diagnostics.Process
    $pAdb.StartInfo.FileName = "adb"
    if ($Serial) { $pAdb.StartInfo.Arguments = "-s " + [char]34 + $Serial + [char]34 + " exec-out " + [char]34 + $RemoteCmd + [char]34 }
    else { $pAdb.StartInfo.Arguments = "exec-out " + [char]34 + $RemoteCmd + [char]34 }
    $pAdb.StartInfo.UseShellExecute = $false
    $pAdb.StartInfo.RedirectStandardOutput = $true
    $pAdb.StartInfo.RedirectStandardError = $true

    $pCmp = New-Object System.Diagnostics.Process
    $pCmp.StartInfo.FileName = $comp.Path
    if ($comp.Type -eq "zstd") {
        $pCmp.StartInfo.Arguments = "-T0 -6 -f -o " + [char]34 + $OutFile + [char]34
    } else {
        $pCmp.StartInfo.Arguments = "a -tzstd -mx=6 -si " + [char]34 + $OutFile + [char]34
    }
    $pCmp.StartInfo.UseShellExecute = $false
    $pCmp.StartInfo.RedirectStandardInput = $true
    $pCmp.StartInfo.RedirectStandardOutput = $true
    $pCmp.StartInfo.RedirectStandardError = $true

    $null = $pAdb.Start()
    $null = $pCmp.Start()
    $buf = New-Object byte[] 65536
    [long]$cnt = 0
    while (($n = $pAdb.StandardOutput.BaseStream.Read($buf, 0, $buf.Length)) -gt 0) {
        $pCmp.StandardInput.BaseStream.Write($buf, 0, $n)
        $cnt += $n
    }
    $pCmp.StandardInput.BaseStream.Close()
    $pAdb.WaitForExit(); $pCmp.WaitForExit()
    return $cnt
}

$cur = 0
foreach ($pkg in $selPkgs) {
    $cur++
    Log ((T "UbBkApp") -f @((Get-Date -Format "HH:mm:ss"), $cur, $selPkgs.Count, $pkg)); Write-Host ((T "UbBkApp") -f @((Get-Date -Format "HH:mm:ss"), $cur, $selPkgs.Count, $pkg))
    $pmOut = (_Ub-Adb @("shell","pm","path",$pkg) | Select-Object -First 1) -replace "`r","" -replace "^package:",""
    $apkDir = ($pmOut -replace "/[^/]+$","").Trim()
    $rawBytes += Stream-TarZst "su -c 'tar -cf - -C `"$apkDir`" . --transform=`"s,^\.,apk,`" 2>/dev/null'" (Join-Path $bdir "$pkg.apk.tar.zst")
    $rawBytes += Stream-TarZst "su -c 'tar -cf - --exclude=`"$pkg/cache`" --exclude=`"$pkg/code_cache`" -C /data/data `"$pkg`" 2>/dev/null'" (Join-Path $bdir "$pkg.data.tar.zst")
    $hasExt = ((_Ub-Adb @("shell","[ -d `"/sdcard/Android/data/$pkg`" ] && echo Y")) -join "") -replace "`r",""
    if ($hasExt.Trim() -eq "Y") {
        $rawBytes += Stream-TarZst "su -c 'tar -cf - -C /sdcard/Android/data `"$pkg`" 2>/dev/null'" (Join-Path $bdir "$pkg.extdata.tar.zst")
    }
}

if ($doS) {
    _Ub-Out ((T "UbBkSet") -f @((Get-Date -Format "HH:mm:ss")))
    $lines = foreach ($ns in @("system","secure","global")) {
        _Ub-Adb @("shell","settings","list",$ns) | ForEach-Object { "${ns}:" + ($_ -replace [char]13, "") }
    }
    $setFile = (Join-Path $bdir "_android_settings.txt")
    [System.IO.File]::WriteAllLines($setFile, $lines, (New-Object System.Text.UTF8Encoding $false))
    $rawBytes += (Get-Item $setFile).Length
}

if ($doW) {
    _Ub-Out ((T "UbBkWifi") -f @((Get-Date -Format "HH:mm:ss")))
    $wifiFile = (Join-Path $bdir "_wifi_store.xml")
    $wXml = (_Ub-Adb @("shell","su -c 'cat /data/misc/apexdata/com.android.wifi/WifiConfigStore.xml 2>/dev/null || cat /data/misc/wifi/WifiConfigStore.xml 2>/dev/null'")) -join "`n"
    if ($wXml.Trim()) {
        [System.IO.File]::WriteAllText($wifiFile, $wXml, (New-Object System.Text.UTF8Encoding $false))
        $rawBytes += (Get-Item $wifiFile).Length
    }
}

if ($doC) {
    _Ub-Out ((T "UbBkCall") -f @((Get-Date -Format "HH:mm:ss")))
    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    $cMap = @{
        "_contacts.raw" = "su -c 'content query --uri content://com.android.contacts/data --projection raw_contact_id:mimetype:data1:data2'"
        "_calls.raw"    = "su -c 'content query --uri content://call_log/calls --projection number:date:duration:type:name'"
        "_sms.raw"      = "su -c 'content query --uri content://sms --projection address:date:type:body:read'"
    }
    foreach ($kv in $cMap.GetEnumerator()) {
        $f = Join-Path $bdir $kv.Key
        $txt = (_Ub-Adb @("shell", $kv.Value) | ForEach-Object { $_ -replace "`r","" }) -join "`n"
        [System.IO.File]::WriteAllText($f, $txt, $utf8NoBom)
        $rawBytes += (Get-Item $f).Length
    }
}

if ($doM) {
    _Ub-Out ((T "UbBkMod") -f @((Get-Date -Format "HH:mm:ss")))
    $hasMod = ((_Ub-Adb @("shell","su -c '[ -d /data/adb/modules ] && echo Y'")) -join "") -replace "`r",""
    if ($hasMod.Trim() -eq "Y") {
        $rawBytes += Stream-TarZst "su -c 'tar -cf - -C /data/adb modules 2>/dev/null'" (Join-Path $bdir "_adb_modules.tar.zst")
    }
}

foreach ($fld in $selFolders) {
    Write-Host ((T "UbBkFld") -f @((Get-Date -Format "HH:mm:ss"), $fld))
    $rawBytes += Stream-TarZst "su -c 'tar -cf - --exclude=`"*/.thumbnails`" -C /sdcard `"$fld`" 2>/dev/null'" (Join-Path $bdir "_sdcard_${fld}.tar.zst")
}

$sw.Stop()
[long]$compBytes = (Get-ChildItem $bdir -File | Measure-Object -Property Length -Sum).Sum
[long]$savedBytes = if ($rawBytes -gt $compBytes) { $rawBytes - $compBytes } else { 0 }
Write-Host ("-" * 60)
Log ((T "UbDone") -f @((Get-Date -Format "HH:mm:ss"), $bdir, (_Ub-Dur $sw.Elapsed.TotalSeconds))); Write-Host ((T "UbDone") -f @((Get-Date -Format "HH:mm:ss"), $bdir, (_Ub-Dur $sw.Elapsed.TotalSeconds)))
Log ((T "UbStats") -f @((_Ub-Sz $rawBytes), (_Ub-Sz $compBytes), (_Ub-Sz $savedBytes))); Write-Host ((T "UbStats") -f @((_Ub-Sz $rawBytes), (_Ub-Sz $compBytes), (_Ub-Sz $savedBytes)))

    Log "=== END Invoke-UserBackup ==="
}