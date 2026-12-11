# Huawei MateBook (`KLVL-WXXW` / `acp3x-es83xx`) Linux Audio & Microphone Fix

[Русская версия ниже](#русская-версия)

Fixes **no sound / static noise from speakers**, **non-working built-in microphone**, **3.5mm headset jack switching**, and **loud pops ~3–5 seconds after playback stops** on AMD Ryzen Huawei MateBook laptops using the `acp3x-es83xx` (Everest ES8316 / ESSX8336 + AMD ACP PDM) audio subsystem (tested on **HUAWEI KLVL-WXXW**, Ubuntu 24.04 LTS, kernel `7.0.0-44-generic`).

## Why this happens

On recent Linux kernels (`>= 6.9` / Ubuntu HWE), the kernel machine driver `snd_acp_legacy_mach` (`acp3x-es83xx`) already detects `HUAWEI KLVL-WXXW` (`KLVL-WXX9`, etc.) and registers the sound card. However, userspace `alsa-ucm-conf` on Ubuntu 24.04 (`1.2.10`) is missing the `acp3x-es83xx` UCM2 profile, which causes:

1. **Speakers silent / crackling (`stereo-fallback`)**: `Left/Right Headphone Mixer DAC Switch`, `Speaker Switch`, and mixer gains remain uninitialized/off.
2. **Built-in microphone dead**: PipeWire tries to record from `hw:0,0` (unplugged 3.5mm headset mic) instead of `hw:0,1` (`DMIC capture dmic-hifi-1`).
3. **DMIC DC offset**: Raw `snd_acp_pdm` DMIC stream has a ~30% DC bias.
4. **Loud pop ~3–5s after stopping audio**: WirePlumber suspends idle ALSA sinks (`session.suspend-timeout-seconds = 5`), causing DAPM to power down the ES8316 charge pump and speaker/headphone GPIOs abruptly.

## What this repo installs

- **ALSA UCM2 profile (`ucm2/AMD/acp3x-es83xx/`)**:
  - Initializes all ES8316 mixer switches, volumes, and `DAC Soft Ramp` (in both `BootSequence` and `SectionVerb.EnableSequence`).
  - Exposes `Speaker`, `Headphones` (with `Headphone Switch` GPIO control), `Mic` (ACP PDM DMIC), and `Headset` (`MIC2` / `lin2-rin2` with fixed `DisableSequence`).
- **PipeWire DMIC DC-blocker (`pipewire/10-klwl-dmic-dc-filter.conf`)**:
  - Adds a passive 60 Hz `bq_highpass` filter (`Huawei KLVL Internal Microphone (Clean)`), removing the ~30% DC offset without keeping the mic active when idle.
- **WirePlumber anti-pop rule (`wireplumber/51-klwl-no-suspend.lua` / `.conf`)**:
  - Automatically supports both WirePlumber `0.4.x` (`.lua`) and `0.5+` (`.conf`), setting `session.suspend-timeout-seconds = 0` on `alsa_output.*acp3x-es83xx*`.

## Quick Start

```bash
git clone https://github.com/k0teyka/huawei-klwl-linux-audio-fix.git
cd huawei-klwl-linux-audio-fix
sudo ./install.sh
```

Or test for the current user only (without `sudo`):
```bash
./install.sh --user
```

Verify active devices:
```bash
wpctl status
```

## Diagnostics & Uninstall

Run the read-only diagnostic script (useful for bug reports):
```bash
./diagnose.sh
```

To revert all changes:
```bash
sudo ./uninstall.sh
# or for user-only install:
./uninstall.sh --user
```

---

## Русская версия

Исправление звука и микрофона для ноутбуков **Huawei MateBook** на базе AMD Ryzen с аудиоподсистемой `acp3x-es83xx` (кодек Everest **ES8316 / ESSX8336** + цифровой микрофон **AMD ACP PDM**), протестировано на **HUAWEI KLVL-WXXW** (Ubuntu 24.04.4 LTS, ядро `7.0.0-44-generic`).

### Какие проблемы решает
1. **Нет звука / шуршание в динамиках**: в `alsa-ucm-conf` (`1.2.10` в Ubuntu 24.04) отсутствует профиль UCM2 для `acp3x-es83xx`, из-за чего PipeWire переходит в `stereo-fallback`, а ключи и усиление ES8316 остаются выключенными.
2. **Не работает встроенный микрофон**: без UCM2 система пытается писать с `hw:0,0` (микрофон гарнитуры 3.5 мм) вместо встроенного цифрового массива `hw:0,1` (`DMIC`).
3. **Постоянное смещение (DC offset ~30%) на DMIC**: встроенный фильтр PipeWire `bq_highpass` (60 Гц) убирает постоянную составляющую без влияния на голос.
4. **Громкий щелчок через ~3–5 секунд после остановки трека**: WirePlumber усыпляет выход по таймауту простоя, что отключает питание усилителя/charge pump ES8316. Правило `session.suspend-timeout-seconds = 0` и включённый `DAC Soft Ramp` устраняют щелчки.

### Быстрая установка

```bash
git clone https://github.com/k0teyka/huawei-klwl-linux-audio-fix.git
cd huawei-klwl-linux-audio-fix
sudo ./install.sh
```

Или установка только для текущего пользователя (без `sudo`):
```bash
./install.sh --user
```

Проверка:
```bash
wpctl status
```

### Диагностика и удаление

Собрать диагностическую информацию (без изменений в системе):
```bash
./diagnose.sh
```

Полностью удалить изменения:
```bash
sudo ./uninstall.sh
# или для пользовательской установки:
./uninstall.sh --user
```

### Примечание про звук по HDMI
Если ранее вы пробовали сторонние инструкции и в системе остался `/etc/modprobe.d/blacklist-audio.conf` с `blacklist snd_hda_intel`, он отключает вывод звука через HDMI/DisplayPort (на динамики не влияет). При необходимости его можно удалить вручную:
```bash
sudo rm /etc/modprobe.d/blacklist-audio.conf
```
