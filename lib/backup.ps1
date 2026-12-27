param(
    [ValidateSet("en","ru")][string]$Lang,
    [string]$Serial,
    [switch]$Help
)

if ($Help) { Write-Host "Usage: backup.ps1 [-Lang ru|en] [-Serial <id>]"; exit 0 }

$OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$LangCode = "en"
if ($Lang) { $LangCode = $Lang }
elseif ((Get-Culture).Name -match "^ru") { $LangCode = "ru" }

$M_EN = @{
    NoAdb="No ADB connection or user apps."; NoRoot="ERROR: Root 'su' required."
    Head="User applications: {0}"; Found="Extra: [S]ettings [W]iFi [C]ontacts/Calls/SMS [M]odules [F]olders"
    Exit="  0) Exit"; Prompt="Select (1 4, 10-12, all -5, S W C M F, 0=exit): "; Bye="Exit."
    Bad="[!] Invalid input. Try again."; Sel="Selected: {0} apps, extras: {1}"
    BkApp="[{0}] >>> App ({1}/{2}): {3}"; BkSet="[{0}] >>> Backing up system settings..."
    BkWifi="[{0}] >>> Backing up Wi-Fi networks..."; BkCall="[{0}] >>> Backing up Contacts, CallLog & SMS..."
    BkMod="[{0}] >>> Backing up /data/adb/modules..."; BkFld="[{0}] >>> Backing up /sdcard/{1}..."
    FldHead="Select /sdcard folders (e.g. 1 2, all, 0=skip): "
    Done="[{0}] Done! Saved to: {1} (elapsed: {2})"; Stats="Raw size: {0} -> Compressed: {1} (saved: {2})"
    NoZstd="ERROR: zstd.exe or 7z.exe required for .tar.zst compression."
}
$M_RU = @{
    NoAdb="Нет ADB или пользовательских приложений."; NoRoot="ОШИБКА: Требуется root ('su')."
    Head="Пользовательских приложений: {0}"; Found="Доп.: [S]Настройки [W]iFi [C]Контакты/Звонки/SMS [M]Модули [F]Папки"
    Exit="  0) Выход"; Prompt="Выбор (1 4, 10-12, all -5, S W C M F, 0=выход): "; Bye="Выход."
    Bad="[!] Некорректный ввод. Повторите."; Sel="Выбрано: {0} прил., доп.: {1}"
    BkApp="[{0}] >>> Приложение ({1}/{2}): {3}"; BkSet="[{0}] >>> Бэкап системных настроек..."
    BkWifi="[{0}] >>> Бэкап сетей Wi-Fi..."; BkCall="[{0}] >>> Бэкап контактов, звонков и SMS..."
    BkMod="[{0}] >>> Бэкап модулей /data/adb/modules..."; BkFld="[{0}] >>> Бэкап /sdcard/{1}..."
    FldHead="Выберите папки /sdcard (1 2, all, 0=пропустить): "
    Done="[{0}] Готово! Папка: {1} (время: {2})"; Stats="Исходный размер: {0} -> Сжатый: {1} (сэкономлено: {2})"
    NoZstd="ОШИБКА: Требуется zstd.exe или 7z.exe для сжатия .tar.zst."
}

function T([string]$k) { if ($LangCode -eq "ru" -and $M_RU.ContainsKey($k)) { $M_RU[$k] } else { $M_EN[$k] } }
function Tf([string]$k, [object[]]$a) { (T $k) -f $a }
function Invoke-AdbC([string[]]$a) { if ($Serial) { & adb -s $Serial @a } else { & adb @a } }
function Fmt-Dur([int]$s) { "{0}m {1:D2}s" -f [math]::Floor($s/60), ($s%60) }
function Fmt-Sz([long]$b) {
    if ($b -ge 1GB) { "{0:N2} GiB" -f ($b/1GB) } elseif ($b -ge 1MB) { "{0:N2} MiB" -f ($b/1MB) }
    elseif ($b -ge 1KB) { "{0:N1} KiB" -f ($b/1KB) } else { "$b B" }
}

function Find-Compressor {
    foreach ($cmd in @("zstd.exe","zstd")) { $z = Get-Command $cmd -ErrorAction SilentlyContinue; if ($z) { return @{ Type="zstd"; Path=$z.Source } } }
    foreach ($p in @("$PSScriptRoot\..\7z.exe", "$env:ProgramFiles\7-Zip\7z.exe", "${env:ProgramFiles(x86)}\7-Zip\7z.exe")) { if ($p -and (Test-Path $p)) { return @{ Type="7z"; Path=$p } } }
    foreach ($cmd in @("7z.exe","7z")) { $sz = Get-Command $cmd -ErrorAction SilentlyContinue; if ($sz) { return @{ Type="7z"; Path=$sz.Source } } }
    return $null
}

$comp = Find-Compressor
if (-not $comp) { Write-Host (T "NoZstd") -ForegroundColor Red; exit 1 }

$st = ""
for ($w = 0; $w -lt 15; $w++) {
    $st = ((Invoke-AdbC @("get-state") 2>$null) -join "").Trim()
    if ($st -eq "device") { break }
    Start-Sleep -Seconds 1
}
if ($st -ne "device") { Write-Host (T "NoAdb"); exit 1 }

$st = ""
for ($w = 0; $w -lt 15; $w++) {
    $st = ((Invoke-AdbC @("get-state") 2>$null) -join "").Trim()
    if ($st -eq "device") { break }
    Start-Sleep -Seconds 1
}
if ($st -ne "device") { Write-Host (T "NoAdb"); exit 1 }

$pkgs = @(Invoke-AdbC @("shell","pm","list","packages","-3") 2>$null | ForEach-Object { ($_ -replace "`r","" -replace "^package:","").Trim() } | Where-Object { $_ } | Sort-Object)
$total = $pkgs.Count
if ($total -eq 0) { Write-Host (T "NoAdb"); exit 1 }
if (((Invoke-AdbC @("shell","su -c id") 2>$null) -join "") -notmatch "uid=0") { Write-Host (T "NoRoot") -ForegroundColor Red; exit 1 }

Write-Host (Tf "Head" @($total))
Write-Host ("-" * 60)
Write-Host (T "Exit")
for ($i = 0; $i -lt $total; $i++) { Write-Host ("{0,3}) {1}" -f ($i+1), $pkgs[$i]) }
Write-Host ("-" * 60)
Write-Host (T "Found")

while ($true) {
    [Console]::Write((T "Prompt")); [Console]::Out.Flush(); $choice = (Read-Host).Trim()
    if ($choice -eq "0") { Write-Host (T "Bye"); exit 0 }
    if (-not $choice) { Write-Host (T "Bad"); continue }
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
    Write-Host (T "Bad")
}
$selFolders = @()
if ($doF) {
    $sdDirs = @(Invoke-AdbC @("shell","su -c 'ls -1 /sdcard'") 2>$null | ForEach-Object { ($_ -replace "`r","").Trim() } | Where-Object { $_ -and $_ -notmatch "^(Android|Backups|lost\+found|\.thumbnails|\..*)$" } | Sort-Object)
    if ($sdDirs.Count -gt 0) {
        for ($i = 0; $i -lt $sdDirs.Count; $i++) { Write-Host ("  {0,2}) /sdcard/{1}" -f ($i+1), $sdDirs[$i]) }
        $fCh = Read-Host (T "FldHead")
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
Write-Host (Tf "Sel" @($selPkgs.Count, ($(if ($extras.Count) { $extras -join " " } else { "none" }))))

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
    Write-Host (Tf "BkApp" @((Get-Date -Format "HH:mm:ss"), $cur, $selPkgs.Count, $pkg))
    $pmOut = (Invoke-AdbC @("shell","pm","path",$pkg) | Select-Object -First 1) -replace "`r","" -replace "^package:",""
    $apkDir = ($pmOut -replace "/[^/]+$","").Trim()
    $rawBytes += Stream-TarZst "su -c 'tar -cf - -C `"$apkDir`" . --transform=`"s,^\.,apk,`" 2>/dev/null'" (Join-Path $bdir "$pkg.apk.tar.zst")
    $rawBytes += Stream-TarZst "su -c 'tar -cf - --exclude=`"$pkg/cache`" --exclude=`"$pkg/code_cache`" -C /data/data `"$pkg`" 2>/dev/null'" (Join-Path $bdir "$pkg.data.tar.zst")
    $hasExt = ((Invoke-AdbC @("shell","[ -d `"/sdcard/Android/data/$pkg`" ] && echo Y")) -join "") -replace "`r",""
    if ($hasExt.Trim() -eq "Y") {
        $rawBytes += Stream-TarZst "su -c 'tar -cf - -C /sdcard/Android/data `"$pkg`" 2>/dev/null'" (Join-Path $bdir "$pkg.extdata.tar.zst")
    }
}

if ($doS) {
    Write-Host (Tf "BkSet" @((Get-Date -Format "HH:mm:ss")))
    $lines = foreach ($ns in @("system","secure","global")) {
        Invoke-AdbC @("shell","settings","list",$ns) | ForEach-Object { "${ns}:" + ($_ -replace [char]13, "") }
    }
    $setFile = (Join-Path $bdir "_android_settings.txt")
    [System.IO.File]::WriteAllLines($setFile, $lines, (New-Object System.Text.UTF8Encoding $false))
    $rawBytes += (Get-Item $setFile).Length
}

if ($doW) {
    Write-Host (Tf "BkWifi" @((Get-Date -Format "HH:mm:ss")))
    $wifiFile = (Join-Path $bdir "_wifi_store.xml")
    $wXml = (Invoke-AdbC @("shell","su -c 'cat /data/misc/apexdata/com.android.wifi/WifiConfigStore.xml 2>/dev/null || cat /data/misc/wifi/WifiConfigStore.xml 2>/dev/null'")) -join "`n"
    if ($wXml.Trim()) {
        [System.IO.File]::WriteAllText($wifiFile, $wXml, (New-Object System.Text.UTF8Encoding $false))
        $rawBytes += (Get-Item $wifiFile).Length
    }
}

if ($doC) {
    Write-Host (Tf "BkCall" @((Get-Date -Format "HH:mm:ss")))
    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    $cMap = @{
        "_contacts.raw" = "su -c 'content query --uri content://com.android.contacts/data --projection raw_contact_id:mimetype:data1:data2'"
        "_calls.raw"    = "su -c 'content query --uri content://call_log/calls --projection number:date:duration:type:name'"
        "_sms.raw"      = "su -c 'content query --uri content://sms --projection address:date:type:body:read'"
    }
    foreach ($kv in $cMap.GetEnumerator()) {
        $f = Join-Path $bdir $kv.Key
        $txt = (Invoke-AdbC @("shell", $kv.Value) | ForEach-Object { $_ -replace "`r","" }) -join "`n"
        [System.IO.File]::WriteAllText($f, $txt, $utf8NoBom)
        $rawBytes += (Get-Item $f).Length
    }
}

if ($doM) {
    Write-Host (Tf "BkMod" @((Get-Date -Format "HH:mm:ss")))
    $hasMod = ((Invoke-AdbC @("shell","su -c '[ -d /data/adb/modules ] && echo Y'")) -join "") -replace "`r",""
    if ($hasMod.Trim() -eq "Y") {
        $rawBytes += Stream-TarZst "su -c 'tar -cf - -C /data/adb modules 2>/dev/null'" (Join-Path $bdir "_adb_modules.tar.zst")
    }
}

foreach ($fld in $selFolders) {
    Write-Host (Tf "BkFld" @((Get-Date -Format "HH:mm:ss"), $fld))
    $rawBytes += Stream-TarZst "su -c 'tar -cf - --exclude=`"*/.thumbnails`" -C /sdcard `"$fld`" 2>/dev/null'" (Join-Path $bdir "_sdcard_${fld}.tar.zst")
}

$sw.Stop()
[long]$compBytes = (Get-ChildItem $bdir -File | Measure-Object -Property Length -Sum).Sum
[long]$savedBytes = if ($rawBytes -gt $compBytes) { $rawBytes - $compBytes } else { 0 }
Write-Host ("-" * 60)
Write-Host (Tf "Done" @((Get-Date -Format "HH:mm:ss"), $bdir, (Fmt-Dur $sw.Elapsed.TotalSeconds)))
Write-Host (Tf "Stats" @((Fmt-Sz $rawBytes), (Fmt-Sz $compBytes), (Fmt-Sz $savedBytes)))
