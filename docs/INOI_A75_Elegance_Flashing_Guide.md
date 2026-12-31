# INOI A75 Elegance (MT6789): Полная шпаргалка по прошивке, разблокировке и установке GSI

> **Важное примечание:** Этот документ создан при участии ИИ. Информация может содержать неточности — используйте команды с осторожностью, делайте резервные копии разделов и проверяйте пути к файлам перед выполнением.

> **Актуально для базы:** Stock V7 (`INOI_A750_NEEA_U_V7`, ядро `5.10.226`, Android 14) / V6 (`20250828`).  
> **Окружения:** CachyOS (`fish`) и Windows (`PowerShell`).

---

## 1. Проверка статуса и разблокировка загрузчика

*(Если при включении устройства уже отображается предупреждение **`Orange State`** — загрузчик открыт, этот раздел можно пропустить).*

### Быстрая проверка статуса
* **Из загруженного Android (ADB):**
  ```fish
  adb shell getprop ro.boot.flash.locked
  # 0 — разблокирован | 1 — заблокирован
  ```
* **Из режима Fastboot:**
  ```fish
  fastboot getvar unlocked
  # unlocked: yes — разблокирован | unlocked: no — заблокирован
  ```

### Процедура разблокировки (полностью стирает `/data`)
1. В стоковом Android откройте *Настройки → О телефоне* и нажмите 7 раз на **Номер сборки**.
2. Перейдите в *Настройки → Система → Для разработчиков* и активируйте:
   * **Заводская разблокировка (OEM Unlocking)**
   * **Отладка по USB (USB Debugging)**
3. Перезагрузите телефон в загрузчик и выполните команду разблокировки:
   ```fish
   adb reboot bootloader
   fastboot flashing unlock
   ```
4. На экране телефона подтвердите действие нажатием кнопки **Громкость Вверх (`Vol+`)**, затем перезагрузите устройство:
   ```fish
   fastboot reboot
   ```

---

## 2. Отключение проверок AVB (`vbmeta`) и установка Custom Recovery

Выполняется в обычном режиме **`fastboot` (`bootloader`)** из директории с файлами стоковой прошивки (V7 или V6).

> **Важный технический нюанс:** В стоковых прошивках INOI A75 файл `vbmeta.img` имеет размер **8192 байта** (`8 КБ`). Свежие сборки `fastboot` в Linux (`android-tools` 35+) корректно переписывают его стандартными флагами `--disable-verity --disable-verification`. В старых версиях `fastboot.exe` (особенно в Windows) может возникать ошибка `Failed to find AVB_MAGIC at offset: 0` — в этом случае используется ручной патч 123-го байта (`0x03`).

### Для CachyOS (`fish`)
```fish
# 1. Выставляем активный слот A
fastboot set_active a

# 2а. Прямое отключение проверок (актуальный fastboot в CachyOS):
fastboot --disable-verity --disable-verification flash vbmeta_a vbmeta.img

# 2б. Резервный вариант (ручной патч 8-КБ vbmeta.img на Python):
#python3 -c 'b = bytearray(open("vbmeta.img", "rb").read()); b[123] = 3; open("vbmeta_patched.img", "wb").write(b)'
#$b = [IO.File]::ReadAllBytes("vbmeta.img"); $b[123] = 3; [IO.File]::WriteAllBytes("vbmeta_patched.img", $b) — Для Windows (`PowerShell`)
#fastboot flash vbmeta_a vbmeta_patched.img

# 3. Если в папке стока присутствуют vbmeta_system.img и vbmeta_vendor.img:
fastboot --disable-verity --disable-verification flash vbmeta_system_a vbmeta_system.img
fastboot --disable-verity --disable-verification flash vbmeta_vendor_a vbmeta_vendor.img

# 4. Прошиваем OrangeFox (строго под свою ревизию стока: V7 для V7, V6 для V6)
fastboot flash vendor_boot_a путь/к/orangefox.img
```

*(Опционально: если планируется использование A/B OTA-обновлений с переключением на слот B, продублируйте отключение верификации на `vbmeta_b`).*
```fish
fastboot --disable-verity --disable-verification flash vbmeta_b vbmeta.img
fastboot --disable-verity --disable-verification flash vbmeta_system_b vbmeta_system.img
fastboot --disable-verity --disable-verification flash vbmeta_vendor_b vbmeta_vendor.img
```

---

## 3. Переразметка `super` и прошивка GSI

Раздел `super` на INOI A75 имеет объём **9.0 ГБ**. Чтобы освободить место для крупных GSI-образов (`EXT4` или `EROFS`) и избежать ошибки нехватки места при автоматическом ресайзе `system_a`, удаляются неиспользуемые динамические разделы.

> **Критически важно:** Никогда не удаляйте и не перезаписывайте разделы **`vendor_a`**, **`vendor_dlkm_a`** и **`odm_dlkm_a`** — в них находятся аппаратные драйверы и библиотеки ревизии V7/V6.

1. **Распакуйте `.img.xz` (если образ сжат):**
   ```fish
   xz -dk -T0 образ_GSI.img.xz
   ```

2. **Переведите устройство из обычного `fastboot` в пользовательский загрузчик `fastbootd`:**
   ```fish
   fastboot reboot fastboot
   ```
   *(Убедитесь, что на экране телефона отображается меню **`fastbootd`**, а `fastboot getvar is-userspace` возвращает `yes`).*

3. **Очистите лишние логические разделы внутри `super`:**
   ```fish
   fastboot delete-logical-partition product_a
   fastboot delete-logical-partition system_ext_a
   fastboot delete-logical-partition system_b
   fastboot delete-logical-partition product_b
   fastboot delete-logical-partition system_ext_b
   ```

4. **Создайте минимальные разделы размером 1 МБ (`1048576` байт) или 4 МБ (`4194304` байт):**
   *(Нужно для корректного создания блочного устройства `/dev/block/mapper/system_b` и обхода ошибок проверки нулевого размера в скриптах OTA / установщиках, без расхода полезного места в `super`).*
   ```fish
   fastboot create-logical-partition product_a 1048576
   fastboot create-logical-partition system_ext_a 1048576
   fastboot create-logical-partition system_b 1048576
   fastboot create-logical-partition product_b 1048576
   fastboot create-logical-partition system_ext_b 1048576
   ```
*(Опционально: если планируется переустановка GSI можно пересоздать и `system_a`).*
   ```fish
   fastboot delete-logical-partition system_a
   fastboot create-logical-partition system_a 1048576
   ```

5. **Прошейте распакованный RAW-образ `.img` в `system_a`** (актуальный `fastboot` автоматически изменит размер `system_a` под объём образа):
   ```fish
   fastboot flash system_a путь/к/образу_GSI.img
   ```

6. **Выполните обязательный сброс пользовательских данных (`Format Data`):**
   ```fish
   fastboot reboot recovery
   ```
   * В OrangeFox перейдите в **Wipe → Format Data**, введите **`yes`** и подтвердите (устраняет проблемы с шифрованием FBE от предыдущей системы).
   * Нажмите **Reboot → System**.

---

## 4. Получение Root (KernelSU) на стоковом ядре `5.10.226` (база V7)

* Используйте только оригинальный **`boot.img` от текущей ревизии V7**, чтобы сохранить полную совместимость GKI KMI с модулями в `vendor_dlkm_a`.
* Не используйте `boot.img` от других ревизий (V6) или тестовых ядер (6.12+) без полной замены соответствующего вендора и загрузчика.

### Порядок установки
1. Скопируйте стоковый `boot.img` (из папки прошивки V7) во внутреннюю память телефона (`/sdcard/Download`).
2. Установите актуальный менеджер **KernelSU Next** (или классический **KernelSU**).
3. В менеджере выберите **Установить (Install) → Выбрать и пропатчить файл (Select and patch a file)** и укажите стоковый `boot.img`.
4. Перенесите готовый файл `kernelsu_patched_....img` на ПК и прошейте **строго в `boot_a`** (не трогая `vendor_boot_a`, чтобы не затереть OrangeFox):
   ```fish
   adb reboot bootloader
   fastboot flash boot_a путь/к/kernelsu_patched.img
   fastboot reboot
   ```

---

## 5. Скрытие разблокировки загрузчика и Orange State (Патч LK / Fenrir)

Модифицированный загрузчик **`lk`** (на базе проекта **Fenrir** от R0rt1z2) подменяет `boot state` на уровне кода.

### Что даёт патч `lk`:
* Полностью убирает надпись **`Orange State`** и **5-секундную задержку** при включении смартфона.
* Система и банковские / корпоративные приложения видят загрузчик как **заблокированный**.
* Помогает в прохождении **Play Integrity (`BASIC` + `DEVICE`)**.

> **Критически важно:** Перед прошивкой модифицированного `lk` **обязательно сделайте резервную копию стокового раздела `lk`** и строго проверяйте совместимость ревизии прошивки (`NEEA_U_V6_20250828`, `NEEA_U_V4_20241226` или универсальный патч `IDFW`). Несовместимый `lk` приведёт к циклической перезагрузке на уровне Preloader.

### Порядок установки
1. **Сделайте бэкап стокового раздела `lk` (из загруженной ОС с правами root):**
   ```fish
   adb shell su -c "dd if=/dev/block/by-name/lk_a of=/sdcard/Download/lk_a_stock.bin"
   adb shell su -c "dd if=/dev/block/by-name/lk_b of=/sdcard/Download/lk_b_stock.bin"
   adb pull /sdcard/Download/lk_a_stock.bin .
   adb pull /sdcard/Download/lk_b_stock.bin .
   ```
   *(Либо слейте раздел `lk` через вкладку **Readback** в SP Flash Tool V6).*

2. **Узнайте текущий активный слот и прошейте патченый `lk` в активный слот (`lk_a` или `lk_b`):**
   ```fish
   adb reboot bootloader
   fastboot getvar current-slot

   # Если активен слот a:
   fastboot flash lk_a lk_a-fenrir_NEEA_U_V6_20250828.bin

   # Если активен слот b:
   fastboot flash lk_b lk_b-fenrir_NEEA_U_V6_20250828.bin

   fastboot reboot
   ```

---

## 6. Полезные команды и диагностика

### Проверка состояния разделов и монтирования (из загруженной ОС)
```fish
# Версия и дата сборки ядра
adb shell cat /proc/version >> info.txt

# Свободное место на смонтированных разделах и SD-карте
adb shell df -h >> info.txt

# Список активных логических разделов в super
adb shell ls -l /dev/block/mapper/ >> info.txt

# Подробная таблица разделов контейнера super (требует root)
adb shell su -c "lpdump" >> info.txt
```

### Работа с приложениями (CachyOS / `fish`)
* **Массовая установка `.apk` и любых split-архивов (`.apks`, `.xapk`, `.apkm`) из текущей директории с выдачей разрешений:**
  ```fish
  for f in *.apk *.apks *.xapk *.apkm
    test -e "$f"; or continue
    if string match -q "*.apk" "$f"
        adb install -g "$f"
    else
        set tmp (mktemp -d)
        unzip -q "$f" "*.apk" -d "$tmp"
        adb install-multiple -g (find "$tmp" -name "*.apk")
        rm -rf "$tmp"
    end
  end
  ```
* **Отвязка/отключение ненужных системных пакетов без root (не слетает после автообновлений Google Play):**
  ```fish
  adb shell pm uninstall -k --user 0 имя.пакета
  ```
* **Возврат ранее отвязанного системного пакета:**
  ```fish
  adb shell cmd package install-existing имя.пакета
  ```

### Распаковка `payload.bin` (если нужно извлечь образы из A/B OTA-архива)
* **CachyOS (`fish`):**
  ```fish
  payload-dumper-go -o ./out путь/к/прошивке.zip
  ```
* **Windows (`PowerShell`):**
  ```powershell
  .\payload-dumper-go.exe -o .\out путь\к\прошивке.zip
  ```

---

## 7. Аварийное восстановление (Unbrick через SP Flash Tool V6)

Применяется при циклической перезагрузке в чёрном экране (зависание на уровне Preloader / AVB / несовместимого `lk`) или после неудачных экспериментов с ядрами.

1. Запустите **SP Flash Tool V6** (в Linux предварительно убедитесь, что отключён `ModemManager`) и загрузите XML-конфигурацию соответствующей стоковой прошивки (**V7** или **V6**).
2. **Вариант А — Быстрое восстановление загрузчика и ядра (с сохранением данных и IMEI):**
   * Выберите режим **`Download Only`**.
   * Снимите все галочки и оставьте отмеченными только: `lk` (если менялся), `boot`, `vendor_boot`, `dtbo`, `vbmeta` (и `vbmeta_system`, `vbmeta_vendor`, если присутствуют).
3. **Вариант Б — Полный сброс разметки `super` и PMT к заводскому виду:**
   * Выберите режим **`Firmware Upgrade`** и убедитесь, что отмечены **все** разделы.
   * *(Внимание: не используйте режим `Format All + Download`, чтобы не затереть калибровки NVRAM и IMEI).*
4. Нажмите зелёную кнопку **Download** и просто перезагрузите смартфон (или подключите выключенный телефон по USB) — **INOI A75** штатно открывает порт `MediaTek Preloader (/dev/ttyACM0)` на 1–2 секунды без зажатия кнопок и без auth-файлов (`SLA/DAA`).
   * *Примечание:* Зажимать обе кнопки громкости (**`Vol+` и `Vol-`**) при подключении кабеля для входа в **BROM** нужно только при повреждении самого раздела `preloader`.
