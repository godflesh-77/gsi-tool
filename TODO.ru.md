# TODO

## Идеи (не срочно)
- [ ] Флаг `-Admin` для Windows (сделано в 1.1.0)
- [ ] Автоматическая проверка обновлений скрипта через Codeberg API
- [ ] Экспорт отчёта о прошивке в JSON

## 1.2.0
- [ ] DSU Sideloader integration — запуск второй GSI без изменения слотов
- [ ] Клон слота A → B — дублирование system/vendor/boot/dtbo
- [ ] Auto-defragment super — дефрагментация контейнера super через lptools
- [ ] `lpmake` on-device — пересборка super на устройстве, если GSI не влезает
- [ ] `set -u` в Linux (после аудита всех переменных)
- [ ] Объединение helper-вызовов в `super_prep` (Linux)
- [ ] Финальный smoke-тест на живом GSI (Lunaris)

## Выполнено в 1.2.0 (2026-12-26)
- [x] Разделение `gsi-tool.sh` и `gsi-tool.ps1` на модули `lib/` и обновление `arc.sh` / `arc.cmd`
- [x] Унификация логики бэкапа/восстановления между `.sh` и `.ps1` (`lib/backup.*` и `lib/recover.*` в формате `.tar.zst`)

## Выполнено в 1.1.0 (2026-10-15)
- [x] Флаг `-Admin` для Windows — само-перезапуск через UAC с пробросом аргументов
- [x] Детект Windows Terminal в `.cmd` launcher
- [x] Бэкап критических разделов — nvram/persist/modemst/fsg/fsc/misc/bluetooth/oem через `adb exec-out dd | gzip`
- [x] README, раздел «Связанные документы» со ссылками на RU-доки
- [x] macOS-поддержка убрана из планов

## Выполнено в 1.0.3 (2026-10-10)
- [x] Fix: `.sh` меню не матчило ввод (ANSI-escapes от `clear` попадали в `$c`)
- [x] Fix: 7-Zip version unknown = ложный warning на Linux (баннер идёт в stderr)
- [x] Fix: `logs/` и `backups/` создавались относительно CWD, а не папки скрипта (`SCRIPT_DIR`)

## Выполнено в 1.0.2 (2026-10-09)
- [x] Fix: `.ps1` `Backup-DataStream` не проверял `adb.ExitCode`
- [x] Fix: `.ps1` утечка handle'ов при сбое бэкапа (`.Dispose()` в catch)
- [x] Fix: `.sh` `PIPESTATUS[0]` проверял только adb, не lz4/gzip
- [x] Fix: `.sh` 0-byte архив не удалялся

## Выполнено в 1.0.1 (2026-10-09)
- [x] Fix: `.ps1` `Get-FastbootVar` не пробрасывал `-s Serial`
- [x] Fix: `.ps1` `Wait-Adb` / `Wait-Fastboot` не пробрасывали `-s Serial`
- [x] Fix: `Test-ToolVersions` не считал «version unknown» проблемой
- [x] Fix: `.sh` бэкап без таймаута (`BACKUP_TIMEOUT=3600` добавлен)
- [x] Fix: `.sh` probe `tar --exclude` не отличал adb-fail от no-support
- [x] Fix: `.sh` `resolve_system_image` не показывал `UnpackFailed` пользователю
- [x] Унифицированные шапки `.sh` / `.ps1` / `.cmd`
- [x] Предупреждение про IMEI / MAC / Widevine при бэкапе `/data`
- [x] Прогресс-бар распаковки через `pv` в `.sh`

## Выполнено в 1.0.0 (2026-10-09)
- [x] Порт `backup_data_stream` в PowerShell (Write-Progress + буферный цикл 64 КБ)
- [x] Проверка версий утилит (adb/fastboot ≥ 33.0.0, 7-Zip ≥ 22.00, zstd ≥ 1.0)
- [x] Флаг `--strict-versions` / `-StrictVersions` — жёсткий отказ на любом warning
- [x] Фикс двойного сообщения в Windows `free_super_space` при `fb_reboot error`
- [x] `Pause()` через `[Console]::ReadKey($true)` вместо `Read-Host`
- [x] i18n: добить оставшиеся хардкодные строки в service-функциях
- [x] Критический фикс Linux-бэкапа: `adb exec-out` вместо буферизующего `adb_()`
- [x] Отдельные таймауты flash / backup (были 30 с для всех вызовов)
- [x] `fb_tolerant` на MTK для `reboot fastboot`
- [x] CRLF-strip в wait-хелперах на Linux
- [x] `shopt -s nullglob` в file-select на Linux