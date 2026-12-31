# Changelog

All notable changes to GSI Flash Tool are documented in this file.
Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Versioning: [SemVer](https://semver.org/).

## [Unreleased]

_(nothing yet)_

## [1.2.1] — 2026-12-31

Point release: INOI A75 Elegance (MT6789) flashing support, safer super/vbmeta handling, and split platform archives.

### Added
- **INOI A75 Elegance / MT6789 (`k6789v1_64`) device profile** with automatic detection over ADB/Fastboot and device-specific messaging.
- **Custom Recovery menu item (Service → 4):** auto-selects `vendor_boot_<slot>` on GKI 2.0 devices (no standalone `recovery` partition), falls back to `recovery_<slot>`/`recovery`, with an image picker and a reboot-to-recovery prompt.
- **Patched LK (Fenrir) menu item (Service → 5):** mandatory read-only `lk_a`/`lk_b` raw dump with SHA-256 before any flash, active-slot-only target (`lk_<slot>`), typed `YES` confirmation, and automatic extraction of the Fenrir `.bin` from its release `.zip`.
- **Storage/super diagnostics in Device Info:** `df -h`, `/dev/block/mapper` entries, and full `lpdump` super metadata (root), saved to `logs/super_layout_*.txt`.
- **INOI A75 offline flashing guide** available from Service menu → 7 and shipped in `docs/`.
- **INOI A75 GSI modem/IMS fix action** (Service → 6): the documented `setprop`/`settings`/`pm clear` sequence with root check and optional reboot.
- **Post-flash Format Data guidance** for A75: after a successful GSI flash the tool offers `fastboot reboot recovery` and shows the OrangeFox Wipe → Format Data steps.
- **Split release archives:** `gsi-tool-<ver>.zip` (full), `gsi-tool-<ver>-linux.zip`, `gsi-tool-<ver>-windows.zip`, each with the relevant modules and docs.

### Changed
- **Super rebuild creates 1 MiB placeholder logical partitions** for the opposite `system_<slot>` and both slots' `product`/`system_ext` after deletion (INOI A75 layout), keeping `/dev/block/mapper/system_b` and OTA/setup size checks valid.
- **Fastbootd-aware super rebuild:** waits for `is-userspace=yes` after `fastboot reboot fastboot` before logical partition operations.
- **Slot-aware vbmeta flashing:** targets `vbmeta_<slot>` (and `vbmeta_system`/`vbmeta_vendor` when present); optional vbmeta images whose partition does not exist are skipped.
- **Byte-123 vbmeta patch fallback (`0x03`) is applied only on the documented `AVB_MAGIC` fastboot error**, using a temporary patched copy.
- **Critical partition backup extended for MediaTek:** `lk_a`, `lk_b`, `preloader_a/b`, `nvdata`, `nvcfg` added to the read-only `dd` list (missing partitions are skipped).
- **Log filenames include the process PID**, so rapid consecutive runs no longer share one log file.

### Fixed
- **PowerShell EOF/closed-stdin hot loop:** all menu/selection/SHA/sideload/backup prompts now use an EOF-safe `Read-Prompt` (counterpart of bash `read_prompt`); EOF at a yes/no prompt is treated as “No”.
- **PowerShell Device Info false device match:** the `List of devices attached` header no longer matches the device regex; fixed the null `.Trim()` error when no device is present, and direct `adb`/`fastboot` calls now have stdin closed.
- **PowerShell on Linux/macOS detects native 7-Zip** (`7z`/`7zz`/`7za` on `PATH`) instead of only `7z.exe`/Program Files.
- **Bash 7-Zip version detection** for newer releases (e.g. 26.x) that print a leading blank line.

### Safety
- **Protected partition guard:** `vendor*`, `odm*`, `system_dlkm*`, `vbmeta*`, `boot*`, `lk*`, `preloader*`, modem/NVRAM partitions can never be passed to `delete/create-logical-partition` by the super rebuild.
- **Bootloader status override:** devices with a patched LK (Fenrir) that report `unlocked: no` / `verifiedbootstate=green` while allowing flashes can proceed via an explicit typed confirmation or the new `-ForceUnlock` CLI flag (all overrides are logged).

## [1.2.0] — 2026-12-31

- **Architectural refactor & cross-platform user backup/restore.** Monolithic scripts split into `lib/` modules; interactive app/settings/Wi-Fi/contacts/modules/sdcard backup and restore integrated on both platforms.

### Added
- **User Backup & Restore (Backup Menu 1 & 2, both platforms).** New `lib/backup.libsh` + `lib/recover.libsh` (Linux) and `lib/backup.libps` + `lib/recover.libps` (Windows) modules supporting selective ranges (`all -5 -10-12`), user apps (APK + `/data/data` + `/sdcard/Android/data` + AppOps permissions), system settings, Wi-Fi networks, Contacts/CallLog/SMS, `/data/adb/modules`, and `/sdcard` folders in unified `.tar.zst` format.
- **Modular `lib/` architecture.** Split `gsi-tool.sh` and `gsi-tool.ps1` into focused modules (`i18n.libsh`/`.libps`, `core.libsh`/`.libps`, `images.libsh`/`.libps`, `flash.libsh`/`.libps`, `backup.libsh`/`.libps`, `recover.libsh`/`.libps`) and updated `arc.sh` / `arc.cmd` release packagers to bundle `lib/`.


### Changed
- **Uniform section headers across all 7 module pairs.** Added mirrored section dividers across `gsi-tool.sh` / `gsi-tool.ps1` and all `lib/*.libsh` / `lib/*.libps` modules.

### Fixed
- **PowerShell module root resolution & parser fixes.** Replaced empty `$PSScriptRoot` with `$Script:ROOT_DIR` inside dynamically loaded `.libps` modules, restored corrupted `mimetype` regex in `lib/recover.libps`, and fixed `tr -d '\r'` newline escaping in `gsi-tool.sh`.
- **PowerShell ADB/Fastboot wrappers.** `Invoke-Fb` / `Invoke-Adb` now use `PositionalBinding=$false` so command verbs bind to `$CommandArgs` instead of `[int]$TimeoutSec`; `Format-Args` / `Format-CmdArg` escape embedded quotes.
- **PowerShell flash orchestration.** Pass `$SystemImg` to `Invoke-FreeSuperSpace`, add the missing `flash` verb in `Do-Flash`, call `Confirm-Vbmeta` so `vbmeta.img` is actually flashed, fix `-StrictVersions` propagation, accept `sideload` state during sideload wait, and reset per-image SHA256 confirmation state.
- **PowerShell CLI, UAC & launcher.** Localized `-Help` text with full build ID via new `HelpText` key, quoted UAC relaunch path and matching `pwsh.exe`/`powershell.exe`, 7-Zip/zstd version checks with hard-fail, local `7z.exe`/`zstd.exe` lookup, `$Script:ROOT_DIR`-based backup folders, exit-code and stderr handling in `Stream-TarZst` / restore, and `gsi-tool.cmd` exit-code propagation from Windows Terminal.
- **Linux backup/restore reliability.** `stream_zst` now detects compressor failures via a FIFO and `wait`, `zstd -dc` / `adb push` failures abort destructive restores, and system settings values are shell-escaped before `settings put`.
- **Earlier fixes for backup, ranges, CLI & partition sizing.** Settings backup includes section `S`, range tokens no longer glob-expand, `_ub_adb` respects `-Serial`, `tar --transform` fallback, `IS_AB_DEVICE` update in `flash_gki_cores`, case-insensitive CLI flags with `-Lang` validation, and `zstd`/`python3` presence checks.
- **EOF-safe prompts (Linux).** All interactive `read` calls now go through `read_prompt`: closed stdin / Ctrl+D exits cleanly instead of failing forever and hot-looping the menus on empty choices; EOF at a yes/no prompt is treated as No.
- **No stdin theft by device subprocesses.** Every `adb`/`fastboot` call in the Linux modules (`_ub_adb`, `fb`, `fb_tolerant`, `fb_getvar`, `wait_for_*`, device-info and kill-server) runs with stdin redirected from `/dev/null`, so device commands can no longer consume piped/type-ahead menu answers; the embedded Python contacts restorer uses `stdin=DEVNULL`; failed `settings put` calls are now logged. PowerShell `Invoke-Adb` / `Invoke-Fb` / `Stream-TarZst` likewise redirect and immediately close child stdin.
- **Verified on a real rooted device.** With `android-tools` 37.0.1 installed, the tool was exercised against an INOI A75 Elegance (Android 16, slot A, KernelSU root) reachable as `emulator-5554`: real `adb devices`/`getprop` device info, `Wait-Adb`, menu navigation and the settings-value escaping round-trip all pass.
## [1.1.6] — 2026-11-01

- **Hotfix.** Devices reporting `fastbootd` in `fastboot devices` were never
  detected; Windows critical-partitions backup fixed; `vbmeta_system` support;
  sideload wait-for-device.

### Fixed
- **Critical: devices reporting `fastbootd` were invisible to the tool.**
  `wait_for_fastboot` / `Wait-Fastboot` matched only lines ending in `fastboot`;
  some devices (e.g. INOI A750) report `fastbootd` in every fastboot mode, so
  every fastboot wait timed out on both platforms. Both states are now matched
  (`fastbootd?`).
- **Critical (Windows): `Backup-CriticalPartitions` failed with `dd exit
  code: 1`.** The remote `2>/dev/null` redirect inside the `exec-out` argument
  breaks Windows adb command-line parsing, killing adb instantly. The redirect
  is removed; adb's stderr is now redirected and drained by the process wrapper
  (dd progress is suppressed locally, not on the device).

### Added
- **`vbmeta_system` flashing.** If `vbmeta_system.img` sits next to
  `vbmeta.img`, it is flashed right after vbmeta (required by some devices,
  e.g. INOI A750 clean-flash guides).
- **Sideload: wait-for-device.** After `adb reboot sideload` the script waits
  up to 30 s for the device to reappear and aborts the attempt cleanly if it
  does not, instead of failing the transfer immediately.

## [1.1.5] — 2026-10-30

- **Hotfix.** 7-Zip version detection made robust. Cosmetic; no flashing logic changed.

### Fixed
- **7-Zip version "unparseable" on Linux.** The check ran bare `7z` and took
  the first output line; with stdin closed (`</dev/null`) bare `7z` prints
  nothing in non-tty, so the parse always failed (warn-only on Linux, but
  noisy). Fix: parse the output of `7z i` (banner is always its first line)
  and use `grep -m1`; PowerShell uses the same `i` call. Immune to leading
  blank lines and tty quirks.

## [1.1.4] — 2026-10-30

- **Hotfix (Linux).** Critical-partitions backup was unusable: the root check
  always failed, even on a rooted device. No other logic changed.

### Fixed
- **Critical (Linux): `backup_critical_partitions` root check always failed.**
  `id_out=$(adb_ shell id 2>&1)` captured only the wrapper's own log line:
  `adb_()` swallows command stdout (by design since 1.0.0). On a rooted device
  the script reported "root required", with `id:` containing just the log.
  Fix: direct `adb` call with `2>/dev/null` (and `-s $SERIAL` propagated).
- **Important (Linux): partition existence check always reported "exists".**
  Same capture pattern: the log line echoes the command text including the
  literal "YES", so missing partitions were never skipped and `dd` ran against
  them (failing, with cleanup). Fix: same direct-`adb` call; missing partitions
  are now skipped with a warning, as intended.

## [1.1.3] — 2026-10-26

- **Minor hotfix.** Added a recovery ZIP sideload helper. No changes to the main flashing logic.

### Added
- **Recovery ZIP sideload helper.** Both `.sh` and `.ps1` have a new service-menu option (`5`) to flash `.zip` files via `adb sideload` — for preparation scripts (e.g. `ABPREPA75.zip`), stock recovery packages, or Magisk, which cannot be flashed via `fastboot`. Supports flashing several ZIPs in a row and validates success via the `Total xfer: 1.00x` output. `adb reboot sideload` is used to enter sideload mode directly; in manual recovery mode the script asks to ensure the device is in "Apply from ADB" mode.
- **Explicit disclaimer in README.** Warning about warranty voiding, brick risk, and data loss at the top of the document.


## [1.1.2] — 2026-10-24

- **Hotfix.** CLI flag parity between platforms. No flashing-logic changes.

### Fixed
- **Linux CLI flags now match Windows and README.** `-Version`, `-Help`,
  `-Serial <id>` (both `-Serial X` and `-Serial=X`), `-Lang ru|en` (both
  forms) and `-StrictVersions` are accepted on both platforms. Previously
  bash only understood `--version/--help/--serial=...` style, while README
  documented the `-Version/-Help/-Serial/-StrictVersions` names without a
  platform note — on Linux those names were silently ignored.
- **Unknown options are now an explicit error** (`exit 1`) instead of being
  silently swallowed — a typo such as `--strcit-versions` previously ran the
  tool as if no flag was given at all.


## [1.1.1] — 2026-10-23

- **Hotfix.** Review-driven safety and correctness fixes. No new features.

### Fixed
- **Slot selection broken on Linux.** `sanitize_choice` stripped non-digits, so
  "flash to specified slot" always fell back to the current slot.
- **`local` outside a function** in the Linux main loop (switch-slot menu
  printed an error every time).
- **Ctrl+C protection actually implemented (Linux).** `trap` on INT refuses
  interruption while `super` reconstruction (delete/create logical partitions)
  is in progress. README previously claimed this existed — it did not.
- **vbmeta flashed before any verification (Windows & Linux).** Split into
  prepare/flash stages: SHA256 verification and the user's final confirmation
  now run before vbmeta is touched. All confirmations moved into the
  bootloader (before the fastbootd reboot), since vbmeta is a physical
  partition.
- **tar `--exclude` probe never matched on Windows** (`$?` was interpolated
  into the probe string) and ran a full `/data` scan on both platforms. Now
  checked via `tar --help`.
- **7z unpacked into CWD instead of the image's folder** (`Resolve-SystemImage`).
- **Linux: images searched in CWD** while logs went to the script dir — the
  script now `cd`s to its own directory; build hash only taken from the tool's
  own repo.
- `erase cache` only on non-A/B devices; `set_active` result checked; `devices`
  propagates `-s <serial>`; `init_boot` excluded from GSI candidates;
  `Get-SlotCount` cast hardened.
- **Clean exit to shell (Linux).** On exit and on Ctrl+C the INT trap is
  reset and `stty sane` is restored (terminal no longer hangs returning to
  bash/fish); `adb`/`fastboot`/`7z`/`zstd` version checks and the device-list
  menu run with stdin detached from the terminal (`</dev/null`);
  `adb kill-server` on exit releases any adb server still holding terminal fds.
- **1.1.1 integration fixes.** `set_active` failure now aborts before
  `reboot` (the device previously rebooted into a slot whose system had just
  been deleted); `.cmd` pauses only on error — success paths already pause
  inside the script (double pause removed, menu exit still pauses);
  Linux slot prompt re-asks on invalid input instead of silently falling
  back to the current slot.

## [1.1.0] — 2026-10-15

- **Minor release.** Two new features plus accumulated backlog cleanup.
  Codeberg is now the primary repository.

### Added
- **`-Admin` flag (Windows).** `gsi-tool.ps1 -Admin` (or `gsi-tool.cmd -Admin`)
  self-relaunches via UAC if not already elevated. Useful when `logs/` needs
  admin rights (e.g. script placed under `C:\Program Files\`). All other
  CLI flags (`-Lang`, `-Serial`, `-StrictVersions`) are forwarded to the
  elevated instance.
- **Windows Terminal detection in `.cmd`.** If `wt.exe` is present, the
  launcher runs the script inside Windows Terminal (nicer resize, tabs,
  Unicode). Falls back to plain `powershell.exe` otherwise.
- **Critical partitions backup (both platforms).** New service menu item:
  reads `nvram`, `persist`, `modemst1`, `modemst2`, `fsg`, `fsc`, `misc`,
  `bluetooth`, `oem` via `adb exec-out dd | gzip`. Requires root
  (`adb shell id` → `uid=0`). Output:
  `backups/partitions_YYYYMMDD_HHMMSS/<name>.img.gz` + `metadata.txt`
  with sizes and SHA256 hashes. Missing partitions are skipped with a
  warning; zero-byte or failed reads are cleaned up.

### Changed
- **Version bumped 1.0.3 → 1.1.0.**
- **Primary repository moved to Codeberg** (https://codeberg.org/godflesh-77/gsi-tool).
  GitHub (`godflesh-77/gsi-tool`) is now a read-only push-mirror.
- **README: new "Related documents" section** with links to localised
  CHANGELOG / ROADMAP / TODO.
- **macOS support removed from roadmap** — no practical demand.

## [1.0.3] — 2026-10-10

- **Hotfix (Linux).** Found in 1.0.2: the menu did not respond to input —
  items 0-6 fell through `case` without matching, and the script looped on
  redrawing the menu. Also a spurious 7-Zip warning and relative-path logs.

### Fixed
- **Critical (Linux): menu did not match user choice.**
  Cause: `c=$(show_main_menu)` captured stdout of `show_main_menu`, which
  started with `clear`. `clear` writes ANSI escape sequences (`\e[H\e[2J`)
  to stdout → they landed in `$c` before the digit. `case` saw
  `"\e[H\e[2J...1"` instead of `"1"` and matched **no** branch. Item 0
  did not exit, item 6 did not open the service menu, item 1 did not
  print devices.
  Fix: menus no longer captured via `$( )` — they write choice into global
  `MENU_CHOICE`, caller reads it. Plus helper `sanitize_choice` strips
  CR/ESC/non-printables and keeps the first digit (defends against CRLF
  terminals and dirty input). Same fix applied to `show_action_menu` and
  `show_service_menu`.
- **Medium (Linux): 7-Zip version unknown = spurious warning.**
  `check_tool_versions` parsed 7z version via `7z 2>/dev/null | ...`, but
  many 7z builds print the banner to **stderr**. Result: version not
  recognized, script showed a warning + required confirm. Fix: `2>&1`.
  Also — on Linux 7z is **optional**, so "version unknown" no longer
  counts as a problem (does not affect `--strict-versions`).
- **Medium (Linux): `logs/` and `backups/` were created relative to CWD.**
  Running `bash /path/to/gsi-tool.sh` from another directory sent the log
  to `./logs/` of the **current** folder instead of next to the script.
  Windows version has no such problem (`$PSScriptRoot` is absolute).
  Fix: `SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"` at the
  top of the script; `LOG_DIR` and `backup_dir` are now anchored to it.

### Changed
- **Version bumped 1.0.2 → 1.0.3.** `TOOL_VERSION` in `.sh` / `.ps1`,
  `.cmd` header, `title`.
- **`.sh`: new helper `sanitize_choice`** — single point for cleaning user
  input across all menus and file-selects.
- **`.sh`: global `MENU_CHOICE`** — instead of capturing function output
  via `$( )`.

## [1.0.2] — 2026-10-09

- **Patch release.** Closes 4 defects in the `/data` backup pipeline found
  during the 1.0.1 audit. Errors were silent — the script reported
  "Backup OK" on truncated archives. No new features.

### Fixed
- **Critical (PowerShell): `Backup-DataStream` did not check `adb.ExitCode`.**
  Scenario: phone disconnects mid-stream → `adb exec-out` dies → `.Read()`
  returns 0 → `7z` receives EOF, packs what it got and returns
  `ExitCode = 0`. Script printed `Backup OK` on a truncated archive.
  Fix: `if ($adbRc -ne 0 -or $szRc -ne 0)` → `BackupFailed` + remove the
  broken archive (`Remove-Item -Force`).
- **Critical (PowerShell): handle leak on backup failure.**
  In `catch`, `.Kill()` was called without `.Dispose()`. Repeated failures
  accumulated unreleased process handles. Fix: `.Dispose()` called in the
  success branch (right after reading `ExitCode`) and in `catch` (after
  `Kill`, regardless of its success).
- **Critical (Linux): `PIPESTATUS[0]` checked only `adb`, not `lz4`/`gzip`.**
  Scenario: PC runs out of space → `lz4` fails → `PIPESTATUS[1] -ne 0` is
  ignored, script reads `PIPESTATUS[0]` (`adb`, OK) and prints `Backup OK`
  on an empty/broken file. Fix: capture the full `PIPESTATUS` array
  **immediately after the pipe** (bare assignment, no `local`, so it does
  not reset the values), check both rcs; `rm -f` the broken archive on any
  failure.
- **Medium (Linux): 0-byte archive was not removed.** If `adb` finished
  fine but `tar` on the device returned an empty stream, a zero-size file
  remained. Fix: explicit `stat -c%s` check and `rm -f` on zero. Plus
  parity with the Windows version (same defensive check added there).

### Changed
- **Version bumped 1.0.1 → 1.0.2.** `TOOL_VERSION` in `.sh` / `.ps1`,
  `.cmd` header, `title`.
- **`.ps1`: `Invoke-Fb` / `Invoke-Adb` — `.Dispose()` after reading
  `ExitCode`** (not only in the timeout branch). Releases handles on the
  normal path.
- **`.sh`: `rc_array` instead of a single `rc`** — to preserve the full
  `PIPESTATUS` across both branches (lz4/gzip).

## [1.0.1] — 2026-10-09

- **Fix release.** Closes bugs found while re-reading 1.0.0. Plus trivial
  improvements deferred earlier: unified headers, IMEI/MAC/Widevine warning,
  `pv` decompression progress. No new major features.

### Added
- **Unified headers for `.sh` / `.ps1` / `.cmd`.** Single format: name,
  version, platform, purpose, repository URL, license.
- **IMEI / MAC / Widevine warning during `/data` backup** (both
  platforms). After the main `BackupWarning`, two lines are printed:
  `/data` backup does NOT include IMEI, Wi-Fi/BT MAC, or Widevine keys —
  they live in `/persist`, `/nvram`, `/modemst*`, `/misc`. New i18n
  keys: `BackupCriticalWarn`, `BackupCriticalHint`.
- **`pv` decompression progress bar on Linux.** New helper
  `decompress_with_progress` wraps `unxz` / `gunzip` / `zstd` in a pipe
  with `pv -s <size>` (percent + ETA + speed). Shown only if `pv` is
  installed and `stderr` is a terminal. On decompressor failure the
  temporary file is removed (`rm -f "$out"`), so no gigabyte-sized
  fragments are left behind. New key `UnpackProgress`.

### Fixed
- **Critical (PowerShell): `Get-FastbootVar` did not pass `-s Serial`.**
  With two connected devices, `current-slot`, `slot-count`, `unlocked`,
  `secure`, `get_unlock_ability`, `is-userspace` went to a random device.
  `Test-BootloaderUnlocked`, `Get-CurrentSlot`, `Get-SlotCount`,
  `Test-Userspace` worked on the wrong device.
  Fix: build `@('-s', $Serial, 'getvar', $name)` and invoke via array
  splatting.
- **Critical (PowerShell): `Wait-Adb` / `Wait-Fastboot` did not pass `-s Serial`.**
  The wait loop could see a foreign device and return `$true` prematurely
  — all subsequent commands went to the wrong target.
  Fix: shared helpers `Get-AdbDevices` / `Get-FastbootDevices` that build
  arguments with `-s`.
- **Important (both): `Test-ToolVersions` did not increment the problem
  counter on "version unknown".** As a result, `-StrictVersions` /
  `--strict-versions` missed the case "adb present but version unparsable"
  (new numbering, localized output, custom build). Fix: `$problems++` in
  both "unknown" branches (adb, fastboot, 7-Zip, zstd on Linux).
- **Important (Linux): `backup_data_stream` had no timeout.** In `.ps1`
  `BACKUP_TIMEOUT=3600` existed; in `.sh` — not. If `adb exec-out` hung
  mid-stream (USB driver, drive disconnected), `pv` and `lz4` waited
  forever. Fix: `BACKUP_TIMEOUT=3600` + `timeout` around `adb`;
  distinguish rc=124 (timeout) from other non-zeros.
- **Important (Linux): `tar --exclude` probe could not distinguish "tar
  doesn't support it" from "adb died".** On adb loss, the probe returned
  empty `pout`, script went to "full backup", which failed with an unclear
  error. Fix: echo-marker `ADB_OK` in the probe, separate hard-fail on adb
  loss.
- **Medium (Linux): `resolve_system_image` logged decompression errors
  only to the file (`log_err`), did not show them to the user.** In `.ps1`
  the branches already showed `Say 'UnpackFailed'`; in `.sh` — not. Fix:
  `tf UnpackFailed ... >&2` in every branch.

### Changed
- **Version bumped 1.0.0 → 1.0.1.** `TOOL_VERSION` in `.sh` / `.ps1`,
  `.cmd` header, `title`.
- **`.ps1`: added helpers `Get-AdbDevices` / `Get-FastbootDevices`** —
  single point for building `devices` args with `-s`.
- **Log header:** `Serial: ...` (or `(auto)`) added to SESSION START, so
  the log shows whether `-Serial` was given.

## [1.0.0] — 2026-10-09

- **First stable release.** Full Windows/Linux parity for backup and
  version-check features, strict mode, critical fix for Linux streaming bug,
  unified i18n and Pause behavior.

### Added
- **`Backup-DataStream` in PowerShell.** Full port of the Linux version:
  `adb exec-out tar` → 64 KB buffered loop → `7z -si` via stdin.
  Progress via `Write-Progress` every 500 ms (`MB @ MB/s`).
  - `stderr` from `adb` goes to the console (no 4-KB deadlock).
  - `WaitForExit()` without timeout after closing 7z stdin.
  - Exceptions force-kill both processes (no orphaned 7z).
  - `-s Serial` propagated into `adb exec-out`.
  - Logging of mount operations and `tar --exclude` probe.
- **`Test-ToolVersions` (both platforms).** Checks not only presence but
  version: `adb ≥ 33.0.0`, `fastboot ≥ 33.0.0`, `7-Zip ≥ 22.00`
  (Windows — required; Linux — optional), `zstd ≥ 1.0` (if installed).
  Three outcomes: "not found" / "version unknown" / "version too old".
- **`-StrictVersions` / `--strict-versions`.** Hard-fail on any version
  problem. Propagated through `.cmd` unchanged (`%*`).
- **`Pause()` via `[Console]::ReadKey($true)`** in PowerShell — really
  "any key", not just Enter. Fallback to `Read-Host` in non-interactive
  environments.
- **i18n: 90+ keys EN/RU** in parity between `.ps1` and `.sh`. Helper
  `tf KEY arg1 ...` in bash (analogous to `-f` in PowerShell) for
  parameterized strings.
- **`fb_tolerant` (bash) / `-Tolerant` (PS)** — non-zero exit from
  `fastboot reboot fastboot` on MTK is not treated as an error. Removes
  the double message `[WARN] fastboot exit` + `[ERROR] TIMEOUT`.
- **Separate timeouts for flash and backup.** `FLASH_TIMEOUT=3600`,
  `BACKUP_TIMEOUT=3600`. Previously `REBOOT_TIMEOUT=30` was used for
  everything, killing 2 GB GSI flashes over USB 2.0 at ~90 s.

### Fixed
- **Critical (Linux): `backup_data_stream` wrote an empty file.**
  The function called `adb_ shell "tar -c ..."`, but `adb_()` uses
  `out=$(...)` and **does not emit to stdout** — the pipe `| pv | lz4`
  received nothing. Meanwhile `rc` was taken from `lz4` (0), not from
  `adb`. The `tar` probe suffered from the same.
  Fix: direct `adb exec-out` (no CRLF conversion of `adb shell`),
  `set -o pipefail` + `PIPESTATUS[0]` for correct `rc`.
- **Critical (PowerShell): `Invoke-Fb` used `REBOOT_TIMEOUT` (30 s) for
  every call, including `fastboot flash`.** A real 2 GB GSI flash was
  consistently killed by the timeout. Fix: `-TimeoutSec` parameter
  (default 30); for flash — 3600.
- **Windows: `Select-SystemImage` could return `.img.xz`, but
  `Resolve-SystemImage` couldn't find `7z.exe`** and returned `$null`
  without a clear reason. Now — a clear `Need 7-Zip for .xz` message
  via i18n.
- **Linux: `interactive_file_select` / `select_system_image` — false
  "file found" when no mask matched.** Due to `shopt -u nullglob` the
  array held a literal `*.img`. Fix: `shopt -s nullglob` + check
  `${#files[@]} -eq 0`.
- **Linux: `wait_for_adb` / `wait_for_fastboot` — CRLF in `adb devices` /
  `fastboot devices` output on MTK.** Added `tr -d '\r'` before `grep`
  (parity with the `.ps1` fix from 0.9.9).
- **Both: `free_super_space` / `Invoke-FreeSuperSpace` — double message on
  MTK-specific non-zero exit of `fastboot reboot fastboot`.** Now via the
  tolerant wrapper.

### Changed
- **Version bumped 0.9.9 → 1.0.0.** `TOOL_VERSION` in `.sh` / `.ps1`,
  `.cmd` header, `title`.
- **`check_tool_versions` (bash)** — rewritten with `version_ge` via
  `sort -V` (semantic comparison, not lexicographic).
- **`gsi-tool.cmd`** — structurally unchanged (`%*` already propagates
  new flags); only version in `title`.
- **All Russian/English strings in `.sh` and `.ps1`** moved into i18n
  tables. Added keys for: SHA256 block, vbmeta, backup, tool check, size
  check, super reconstruction, slot ops, GKI, emergency.

---

## Historical releases (0.9.x)

Earlier versions are documented in Russian. See the repo history for
tags `v0.9.0` through `v0.9.9`. Summary:

- **0.9.9** — PowerShell rewrite (Windows): monolithic `gsi-tool.ps1`,
  EN/RU i18n, tool version check, architecture check, CLI flags
  (`-Lang`, `-Serial`, `-Version`, `-Help`), build identifier
  (`+build.<hash>`), full logging with levels, separate timeouts.
- **0.9.8** — interactive SHA256 verification, decompression progress
  (`-bso0 -bsp1` for 7-Zip).
- **0.9.7 … 0.9.2** — safety-first revisions: fixed `stream_backup`
  deadlock, `set /a` overflow, `check_bootloader_unlocked` gaps,
  fallback backup errorlevel checks.
- **0.9.1 / 0.9.0** — pre-1.0 baseline: sparse-aware size detection,
  4096-align + margin, MTK `set_active` warning, log rotation.
