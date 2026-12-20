#!/usr/bin/env python3
"""Regenerates Aegis Protocol unit selection & order confirmation voice lines.

Sources (all CC0 1.0 or Public Domain, verified via MODEL_CARD / License.txt):
  - Kenney Voiceover Pack #1 (CC0 1.0) for select US military voice lines
  - Piper TTS (MIT) with verified CC0 / Public Domain voice models:
      US:     en_US-joe-medium (CC0), en_US-mike-medium (CC0),
              en_US-norman-medium (PD), en_US-john-medium (PD),
              en_US-kristin-medium (PD)
      Russia: ru_RU-denis-medium (CC0), ru_RU-dmitri-medium (CC0 dataset; Hi-Fi TTS CC BY 4.0 base)
      Iran:   fa_IR-amir-medium (CC0), fa_IR-ganji-medium (CC0),
              fa_IR-reza_ibrahim-medium (CC0)
  - Existing CC0 project sounds: assets/sounds/rotor_loop.wav (aquinn, CC0)

Usage:
  <piper_venv>/bin/python tools/voice/build_voice_lines.py \
      --models-dir <dir_with_onnx_models> \
      --kenney-dir <dir_with_extracted_kenney_voiceover_pack>
"""

from __future__ import annotations

import argparse
import json
import math
import tempfile
import wave
from pathlib import Path

import numpy as np
from scipy import signal
import soundfile as sf

try:
    from piper_tts import PiperVoice, SynthesisConfig
except ImportError:
    from piper import PiperVoice, SynthesisConfig  # type: ignore

SAMPLE_RATE = 22050
TARGET_RMS_DB = -16.0
PEAK_CEILING_DB = -1.5
MAX_DURATION_SEC = 1.42

MODELS: dict[str, str] = {
    "joe": "en_US-joe-medium.onnx",
    "mike": "en_US-mike-medium.onnx",
    "norman": "en_US-norman-medium.onnx",
    "john": "en_US-john-medium.onnx",
    "kristin": "en_US-kristin-medium.onnx",
    "denis": "ru_RU-denis-medium.onnx",
    "dmitri": "ru_RU-dmitri-medium.onnx",
    "amir": "fa_IR-amir-medium.onnx",
    "ganji": "fa_IR-ganji-medium.onnx",
    "reza": "fa_IR-reza_ibrahim-medium.onnx",
}

# Entry format: (source_key, text_or_kenney_relpath, display_gloss)
# If source_key == "kenney", text_or_kenney_relpath is relative to --kenney-dir.
VOICE_LINES: dict[str, dict[str, dict[str, list[tuple[str, str, str]]]]] = {
    "usa": {
        "infantry": {
            "select": [
                ("kenney", "Male/ready.ogg", "Ready"),
                ("joe", "Standing by.", "Standing by"),
                ("mike", "Go ahead.", "Go ahead"),
                ("john", "Squad ready.", "Squad ready"),
                ("joe", "Listening.", "Listening"),
                ("norman", "Reporting in.", "Reporting in"),
            ],
            "move": [
                ("kenney", "Male/war_go_go_go.ogg", "Go, go, go"),
                ("joe", "Moving out.", "Moving out"),
                ("mike", "On the move.", "On the move"),
                ("john", "Double time.", "Double time"),
                ("norman", "Advancing.", "Advancing"),
            ],
            "attack": [
                ("kenney", "Male/war_target_engaged.ogg", "Target engaged"),
                ("kenney", "Male/war_suppressing_fire.ogg", "Suppressing fire"),
                ("joe", "Engaging target.", "Engaging target"),
                ("mike", "Opening fire.", "Opening fire"),
                ("john", "Weapons hot.", "Weapons hot"),
            ],
            "order": [
                ("kenney", "Male/hold.ogg", "Hold"),
                ("joe", "Copy that.", "Copy that"),
                ("mike", "Roger.", "Roger"),
                ("john", "On it.", "On it"),
                ("norman", "Understood.", "Understood"),
            ],
        },
        "vehicle": {
            "select": [
                ("mike", "Armor ready.", "Armor ready"),
                ("joe", "Engine hot.", "Engine hot"),
                ("norman", "Crew standing by.", "Crew standing by"),
                ("john", "Ready to roll.", "Ready to roll"),
                ("mike", "Awaiting orders.", "Awaiting orders"),
                ("joe", "Systems green.", "Systems green"),
            ],
            "move": [
                ("kenney", "Female/war_go_go_go.ogg", "Go, go, go"),
                ("mike", "Rolling out.", "Rolling out"),
                ("joe", "Moving up.", "Moving up"),
                ("norman", "Full throttle.", "Full throttle"),
                ("john", "On the way.", "On the way"),
            ],
            "attack": [
                ("kenney", "Male/war_fire_in_the_hole.ogg", "Fire in the hole"),
                ("mike", "Firing.", "Firing"),
                ("joe", "Target locked.", "Target locked"),
                ("norman", "Engaging armor.", "Engaging armor"),
                ("john", "On target.", "On target"),
            ],
            "order": [
                ("kenney", "Female/war_hold.ogg", "Hold"),
                ("mike", "Affirmative.", "Affirmative"),
                ("joe", "Copy, holding.", "Copy, holding"),
                ("norman", "Deploying now.", "Deploying now"),
                ("john", "Roger that.", "Roger that"),
            ],
        },
        "air": {
            "select": [
                ("kenney", "Female/ready.ogg", "Ready"),
                ("kristin", "On station.", "On station"),
                ("norman", "Airborne, go ahead.", "Airborne, go ahead"),
                ("joe", "Standing by.", "Standing by"),
                ("kristin", "Flight ready.", "Flight ready"),
                ("mike", "Cleared hot.", "Cleared hot"),
            ],
            "move": [
                ("kristin", "Inbound.", "Inbound"),
                ("norman", "Changing vector.", "Changing vector"),
                ("joe", "En route.", "En route"),
                ("kristin", "Heading out.", "Heading out"),
                ("mike", "Vector locked.", "Vector locked"),
            ],
            "attack": [
                ("kenney", "Female/war_target_engaged.ogg", "Target engaged"),
                ("kristin", "Engaging now.", "Engaging now"),
                ("norman", "Weapons free.", "Weapons free"),
                ("joe", "Running in.", "Running in"),
                ("kristin", "Strike inbound.", "Strike inbound"),
            ],
            "order": [
                ("kristin", "Copy.", "Copy"),
                ("norman", "Holding pattern.", "Holding pattern"),
                ("joe", "Wilco.", "Wilco"),
                ("kristin", "Roger, standing by.", "Roger, standing by"),
                ("mike", "Acknowledged.", "Acknowledged"),
            ],
        },
        "building": {
            "select": [
                ("john", "Facility online.", "Facility online"),
                ("kristin", "Operations ready.", "Operations ready"),
                ("joe", "Command ready.", "Command ready"),
                ("john", "Base online.", "Base online"),
                ("kristin", "Ready for orders.", "Ready for orders"),
            ],
            "order": [
                ("john", "Order queued.", "Order queued"),
                ("kristin", "Production started.", "Production started"),
                ("joe", "Rally updated.", "Rally updated"),
                ("john", "Confirmed.", "Confirmed"),
                ("kristin", "Underway.", "Underway"),
            ],
        },
    },
    "russia": {
        "infantry": {
            "select": [
                ("denis", "Готов.", "Ready"),
                ("dmitri", "На связи.", "On comms"),
                ("denis", "Слушаю.", "Listening"),
                ("dmitri", "Жду приказа.", "Awaiting orders"),
                ("denis", "Отряд готов.", "Squad ready"),
                ("dmitri", "На месте.", "In position"),
            ],
            "move": [
                ("denis", "Выдвигаюсь.", "Moving out"),
                ("dmitri", "Вперёд.", "Forward"),
                ("denis", "Идём.", "Moving"),
                ("dmitri", "На позицию.", "To position"),
                ("denis", "Марш.", "March"),
            ],
            "attack": [
                ("denis", "Огонь.", "Fire"),
                ("dmitri", "Цель вижу.", "Target spotted"),
                ("denis", "Атакую.", "Attacking"),
                ("dmitri", "По цели.", "On target"),
                ("denis", "В бой.", "Into combat"),
            ],
            "order": [
                ("denis", "Так точно.", "Affirmative"),
                ("dmitri", "Принял.", "Copy"),
                ("denis", "Есть.", "Understood"),
                ("dmitri", "Держу позицию.", "Holding position"),
                ("denis", "Выполняю.", "Executing"),
            ],
        },
        "vehicle": {
            "select": [
                ("dmitri", "Экипаж готов.", "Crew ready"),
                ("denis", "Броня на связи.", "Armor on comms"),
                ("dmitri", "Мотор готов.", "Engine ready"),
                ("denis", "Ждём команду.", "Awaiting command"),
                ("dmitri", "Готов к бою.", "Combat ready"),
                ("denis", "На приёме.", "Receiving"),
            ],
            "move": [
                ("dmitri", "Полный вперёд.", "Full ahead"),
                ("denis", "Поехали.", "Rolling out"),
                ("dmitri", "На точку.", "To waypoint"),
                ("denis", "Двигаюсь.", "Moving"),
                ("dmitri", "На марш.", "On the march"),
            ],
            "attack": [
                ("dmitri", "Залп.", "Salvo"),
                ("denis", "Бью по цели.", "Engaging target"),
                ("dmitri", "Огонь.", "Fire"),
                ("denis", "Цель взята.", "Target locked"),
                ("dmitri", "Работаем.", "Engaging"),
            ],
            "order": [
                ("dmitri", "Принято.", "Acknowledged"),
                ("denis", "Стой.", "Halt"),
                ("dmitri", "Развёртывание.", "Deploying"),
                ("denis", "Понял.", "Understood"),
                ("dmitri", "Так точно.", "Affirmative"),
            ],
        },
        "air": {
            "select": [
                ("denis", "Борт готов.", "Aircraft ready"),
                ("dmitri", "В воздухе.", "Airborne"),
                ("denis", "На курсе.", "On course"),
                ("dmitri", "Связь чистая.", "Comms clear"),
                ("denis", "Готов к вылету.", "Ready for sortie"),
                ("dmitri", "Слушаю.", "Listening"),
            ],
            "move": [
                ("denis", "Меняю курс.", "Changing vector"),
                ("dmitri", "Иду на точку.", "Heading to point"),
                ("denis", "На перехват.", "Intercepting"),
                ("dmitri", "Курс принят.", "Course set"),
                ("denis", "Подхожу.", "Inbound"),
            ],
            "attack": [
                ("denis", "Пуск.", "Launch"),
                ("dmitri", "Захожу на цель.", "Running in"),
                ("denis", "Удар.", "Strike"),
                ("dmitri", "Цель в прицеле.", "Target locked"),
                ("denis", "Атака.", "Attacking"),
            ],
            "order": [
                ("denis", "Принял.", "Copy"),
                ("dmitri", "Зависаю.", "Holding"),
                ("denis", "Есть.", "Roger"),
                ("dmitri", "Курс держу.", "Holding course"),
                ("denis", "Выполняю.", "Executing"),
            ],
        },
        "building": {
            "select": [
                ("dmitri", "Объект готов.", "Facility ready"),
                ("denis", "База на связи.", "Base online"),
                ("dmitri", "Центр слушает.", "Center listening"),
                ("denis", "Штаб готов.", "HQ ready"),
                ("dmitri", "Системы в норме.", "Systems nominal"),
            ],
            "order": [
                ("dmitri", "Приказ принят.", "Order received"),
                ("denis", "Производство.", "Production started"),
                ("dmitri", "Сбор задан.", "Rally updated"),
                ("denis", "Подтверждаю.", "Confirmed"),
                ("dmitri", "В работе.", "Underway"),
            ],
        },
    },
    "iran": {
        "infantry": {
            "select": [
                ("amir", "آماده.", "Ready"),
                ("reza", "گوش به فرمان.", "Standing by"),
                ("amir", "در خط هستیم.", "On the line"),
                ("ganji", "بفرمایید.", "Go ahead"),
                ("amir", "واحد آماده.", "Unit ready"),
                ("reza", "منتظر دستور.", "Awaiting orders"),
            ],
            "move": [
                ("amir", "حرکت.", "Move"),
                ("reza", "پیشروی.", "Advance"),
                ("amir", "در حال حرکت.", "Moving"),
                ("ganji", "به سمت هدف.", "Toward point"),
                ("amir", "سریع.", "Double time"),
            ],
            "attack": [
                ("amir", "آتش.", "Fire"),
                ("reza", "درگیری.", "Engaging"),
                ("amir", "حمله.", "Attack"),
                ("ganji", "شلیک.", "Firing"),
                ("amir", "هدف قفل شد.", "Target locked"),
            ],
            "order": [
                ("amir", "اطاعت.", "Affirmative"),
                ("reza", "دریافت شد.", "Copy"),
                ("amir", "انجام شد.", "On it"),
                ("ganji", "توقف.", "Hold"),
                ("amir", "تایید.", "Confirmed"),
            ],
        },
        "vehicle": {
            "select": [
                ("ganji", "زرهی آماده.", "Armor ready"),
                ("amir", "خدمه آماده.", "Crew ready"),
                ("ganji", "موتور روشن.", "Engine hot"),
                ("reza", "در موضع.", "In position"),
                ("ganji", "سیستم فعال.", "Systems active"),
                ("amir", "آماده حرکت.", "Ready to roll"),
            ],
            "move": [
                ("ganji", "حرکت می‌کنیم.", "Rolling out"),
                ("amir", "به پیش.", "Forward"),
                ("ganji", "مسیر تایید.", "Route confirmed"),
                ("reza", "اعزام.", "Moving out"),
                ("ganji", "در راه هستیم.", "On the way"),
            ],
            "attack": [
                ("ganji", "آتش کامل.", "Full fire"),
                ("amir", "شلیک مستقیم.", "Direct fire"),
                ("ganji", "در تیررس.", "In range"),
                ("reza", "انهدام هدف.", "Engaging target"),
                ("ganji", "آتش آزاد.", "Weapons free"),
            ],
            "order": [
                ("ganji", "دریافت شد.", "Copy"),
                ("amir", "توقف کامل.", "Full stop"),
                ("ganji", "استقرار.", "Deploying"),
                ("reza", "بسیار خوب.", "Roger"),
                ("ganji", "اجرا می‌شود.", "Executing"),
            ],
        },
        "air": {
            "select": [
                ("amir", "پرواز آماده.", "Flight ready"),
                ("reza", "در آسمان.", "Airborne"),
                ("amir", "تماس برقرار.", "Comms clear"),
                ("ganji", "آماده عملیات.", "Ready for sortie"),
                ("amir", "بفرمایید.", "Go ahead"),
                ("reza", "مسیر باز.", "Clear"),
            ],
            "move": [
                ("amir", "تغییر مسیر.", "Changing vector"),
                ("reza", "به سوی نقطه.", "Heading to point"),
                ("amir", "در مسیر.", "En route"),
                ("ganji", "پرواز.", "Inbound"),
                ("amir", "نزدیک می‌شویم.", "Approaching"),
            ],
            "attack": [
                ("amir", "موشک آماده.", "Weapons hot"),
                ("reza", "حمله هوایی.", "Air strike"),
                ("amir", "قفل راداری.", "Radar lock"),
                ("ganji", "شلیک هوایی.", "Air fire"),
                ("amir", "در حال حمله.", "Attacking"),
            ],
            "order": [
                ("amir", "دریافت.", "Copy"),
                ("reza", "حفظ موقعیت.", "Holding"),
                ("amir", "تایید شد.", "Confirmed"),
                ("ganji", "منتظر.", "Standing by"),
                ("amir", "اجرا.", "Wilco"),
            ],
        },
        "building": {
            "select": [
                ("reza", "پایگاه فعال.", "Base active"),
                ("ganji", "مرکز آماده.", "Center ready"),
                ("reza", "تاسیسات فعال.", "Facility online"),
                ("amir", "فرماندهی.", "Command"),
                ("ganji", "در خدمت.", "Standing by"),
            ],
            "order": [
                ("reza", "ثبت شد.", "Order queued"),
                ("ganji", "تولید آغاز.", "Production started"),
                ("reza", "نقطه تجمع.", "Rally updated"),
                ("amir", "تایید شد.", "Confirmed"),
                ("ganji", "در حال اجرا.", "Underway"),
            ],
        },
    },
}


def db_to_lin(db: float) -> float:
    return 10.0 ** (db / 20.0)


def resample_mono(data: np.ndarray, src_sr: int, dst_sr: int) -> np.ndarray:
    if data.ndim > 1:
        data = np.mean(data, axis=1)
    data = data.astype(np.float32)
    if src_sr != dst_sr:
        g = math.gcd(src_sr, dst_sr)
        data = signal.resample_poly(data, dst_sr // g, src_sr // g).astype(np.float32)
    return data


def trim_silence(x: np.ndarray, sr: int, thresh_db: float = -38.0, pad_ms: float = 18.0) -> np.ndarray:
    peak = float(np.max(np.abs(x))) if len(x) else 0.0
    if peak < 1e-6:
        return x
    thresh = peak * db_to_lin(thresh_db)
    win = max(1, int(sr * 0.01))
    env = np.convolve(np.abs(x), np.ones(win) / win, mode="same")
    idx = np.where(env > thresh)[0]
    if len(idx) == 0:
        return x
    pad = int(sr * pad_ms / 1000.0)
    start = max(0, int(idx[0]) - pad)
    end = min(len(x), int(idx[-1]) + pad)
    return x[start:end]


def bandpass(x: np.ndarray, sr: int, low_hz: float, high_hz: float, order: int = 3) -> np.ndarray:
    nyq = 0.5 * sr
    sos = signal.butter(order, [low_hz / nyq, min(high_hz / nyq, 0.96)], btype="bandpass", output="sos")
    return signal.sosfilt(sos, x).astype(np.float32)


def soft_clip(x: np.ndarray, drive: float) -> np.ndarray:
    return np.tanh(x * drive) / math.tanh(drive)


def simple_compress(x: np.ndarray, sr: int, thresh: float = 0.25, ratio: float = 3.5) -> np.ndarray:
    win = max(1, int(sr * 0.015))
    env = np.sqrt(np.convolve(x * x, np.ones(win) / win, mode="same") + 1e-8)
    gain = np.ones_like(env)
    over = env > thresh
    gain[over] = (thresh + (env[over] - thresh) / ratio) / env[over]
    return (x * gain).astype(np.float32)


def make_ptt_click(faction: str, unit_class: str, sr: int, rng: np.random.Generator) -> np.ndarray:
    """Short radio PTT / intercom key-in click + faction pip."""
    if unit_class == "building":
        # Clean base-ops relay double-click
        dur = int(sr * 0.042)
        t = np.arange(dur, dtype=np.float32) / sr
        f1 = 1050.0 if faction == "usa" else (820.0 if faction == "russia" else 940.0)
        tone = np.sin(2 * np.pi * f1 * t) * np.exp(-t * 85.0) * 0.20
        click = rng.normal(0.0, 0.22, dur).astype(np.float32) * np.exp(-t * 180.0)
        return bandpass(tone + click, sr, 400.0, 3800.0) * 0.75

    dur = int(sr * 0.036)
    t = np.arange(dur, dtype=np.float32) / sr
    burst = rng.normal(0.0, 0.26, dur).astype(np.float32) * np.exp(-t * 140.0)
    if faction == "usa":
        # Subtle NATO dual-chirp PTT click
        freq = np.where(t < 0.015, 1280.0, 1620.0)
        pip = np.sin(2 * np.pi * freq * t) * np.exp(-t * 75.0) * 0.16
    elif faction == "russia":
        # Gritty single-tone VHF roger-key click
        pip = np.tanh(2.4 * np.sin(2 * np.pi * 960.0 * t)) * np.exp(-t * 70.0) * 0.18
    else:
        # Iran: crisp short double-pulse digital chirp
        env = np.where((t < 0.010) | ((t > 0.016) & (t < 0.026)), 1.0, 0.0)
        pip = np.sin(2 * np.pi * 1380.0 * t) * env * 0.16

    if unit_class == "vehicle":
        # Heavier armored intercom toggle thump
        thump = np.sin(2 * np.pi * 210.0 * t) * np.exp(-t * 110.0) * 0.30
        out = burst + pip * 0.8 + thump
    elif unit_class == "air":
        # Crisp UHF headset blip
        uhf = np.sin(2 * np.pi * 1920.0 * t) * np.exp(-t * 95.0) * 0.18
        out = burst * 0.8 + pip + uhf
    else:
        out = burst + pip
    return bandpass(out, sr, 300.0, 3600.0) * 0.75


def make_squelch_tail(faction: str, unit_class: str, sr: int, rng: np.random.Generator) -> np.ndarray:
    dur = int(sr * (0.032 if unit_class == "building" else 0.048))
    t = np.arange(dur, dtype=np.float32) / sr
    noise = rng.normal(0.0, 1.0, dur).astype(np.float32)
    env = np.sin(np.pi * np.clip(t / (dur / sr), 0.0, 1.0)) ** 0.7
    low = 650.0 if faction == "russia" else (550.0 if faction == "iran" else 900.0)
    high = 2600.0 if faction == "russia" else 3400.0
    sq = bandpass(noise, sr, low, high) * env
    scale = 0.09 if unit_class == "building" else (0.17 if faction == "russia" else 0.13)
    return (sq * scale).astype(np.float32)


def make_class_bed(
    unit_class: str,
    length: int,
    sr: int,
    rotor_audio: np.ndarray | None,
    rng: np.random.Generator,
) -> np.ndarray:
    t = np.arange(length, dtype=np.float32) / sr
    if unit_class == "vehicle":
        # Subtle armored hull diesel rumble + intercom hum
        hum = (
            0.50 * np.sin(2 * np.pi * 88.0 * t)
            + 0.32 * np.sin(2 * np.pi * 176.0 * t)
            + 0.20 * np.sin(2 * np.pi * 264.0 * t)
            + 0.25 * bandpass(rng.normal(0.0, 1.0, length).astype(np.float32), sr, 180.0, 750.0)
        )
        return (hum * db_to_lin(-23.0)).astype(np.float32)
    if unit_class == "air":
        # Subtle cockpit rotor/turbine radio bed from CC0 rotor_loop.wav
        if rotor_audio is not None and len(rotor_audio) > 0:
            off = int(rng.integers(0, len(rotor_audio)))
            tiled = np.tile(np.roll(rotor_audio, off), math.ceil(length / len(rotor_audio)) + 1)
            bed = bandpass(tiled[:length], sr, 240.0, 2600.0)
            rms = float(np.sqrt(np.mean(bed * bed) + 1e-8))
            bed = bed / max(rms, 1e-4)
        else:
            bed = bandpass(rng.normal(0.0, 1.0, length).astype(np.float32), sr, 300.0, 2400.0)
        whine = np.sin(2 * np.pi * 1120.0 * t) * 0.10
        return ((bed * 0.12 + whine) * db_to_lin(-14.0)).astype(np.float32)
    if unit_class == "infantry":
        # Faint tactical radio carrier hiss
        hiss = bandpass(rng.normal(0.0, 1.0, length).astype(np.float32), sr, 500.0, 3200.0)
        return (hiss * db_to_lin(-30.0)).astype(np.float32)
    # Building: clean faint room/comms floor
    hiss = bandpass(rng.normal(0.0, 1.0, length).astype(np.float32), sr, 400.0, 3000.0)
    return (hiss * db_to_lin(-36.0)).astype(np.float32)


def process_clip(
    raw: np.ndarray,
    sr: int,
    faction: str,
    unit_class: str,
    rotor_audio: np.ndarray | None,
    seed: int,
) -> np.ndarray:
    rng = np.random.default_rng(seed)
    x = trim_silence(raw, sr)
    peak = float(np.max(np.abs(x))) if len(x) else 1.0
    if peak > 1e-6:
        x = x / peak * 0.85

    # Faction + class EQ and saturation profile
    if unit_class == "infantry":
        low_hz, high_hz, drive = (300.0, 3400.0, 1.8)
    elif unit_class == "vehicle":
        low_hz, high_hz, drive = (250.0, 2850.0, 2.5)
    elif unit_class == "air":
        low_hz, high_hz, drive = (400.0, 3600.0, 2.0)
    else:
        low_hz, high_hz, drive = (220.0, 4200.0, 1.25)

    if faction == "russia":
        drive *= 1.22
        high_hz *= 0.90
    elif faction == "iran":
        low_hz *= 1.06
        drive *= 1.08

    x = bandpass(x, sr, low_hz, high_hz, order=3)
    x = soft_clip(x, drive)
    x = simple_compress(x, sr, thresh=0.22, ratio=3.4)

    # Normalize speech core before layering click, bed, squelch
    rms = float(np.sqrt(np.mean(x * x) + 1e-8))
    x = x * (db_to_lin(TARGET_RMS_DB) / max(rms, 1e-5))

    bed = make_class_bed(unit_class, len(x), sr, rotor_audio, rng)
    click = make_ptt_click(faction, unit_class, sr, rng) * db_to_lin(TARGET_RMS_DB + 4.0)
    squelch = make_squelch_tail(faction, unit_class, sr, rng) * db_to_lin(TARGET_RMS_DB + 4.0)

    # Smooth fade on bed so it sits cleanly inside the PTT gate
    fade_n = min(len(x) // 4, int(sr * 0.015))
    if fade_n > 1:
        ramp = np.linspace(0.0, 1.0, fade_n, dtype=np.float32)
        bed[:fade_n] *= ramp
        bed[-fade_n:] *= ramp[::-1]

    body = x + bed
    out = np.concatenate([click, body, squelch])

    # Enforce strict < 1.5 s cap (target <= MAX_DURATION_SEC)
    max_samples = int(sr * MAX_DURATION_SEC)
    if len(out) > max_samples:
        out = out[:max_samples]
        tail_fade = int(sr * 0.025)
        out[-tail_fade:] *= np.linspace(1.0, 0.0, tail_fade, dtype=np.float32)

    # Final RMS normalize + brickwall ceiling at -1.5 dBTP
    out_rms = float(np.sqrt(np.mean(out * out) + 1e-8))
    out = out * (db_to_lin(TARGET_RMS_DB) / max(out_rms, 1e-5))
    ceiling = db_to_lin(PEAK_CEILING_DB)
    out = np.clip(out, -ceiling, ceiling).astype(np.float32)
    return out


def synthesize_piper(
    voice: PiperVoice, text: str, unit_class: str, length_scale: float
) -> tuple[np.ndarray, int]:
    if unit_class == "air":
        ls = length_scale * 0.88
    elif unit_class == "building":
        ls = length_scale * 0.94
    else:
        ls = length_scale
    cfg = SynthesisConfig(length_scale=ls, noise_scale=0.5, noise_w_scale=0.333)
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=True) as tmp:
        with wave.open(tmp.name, "wb") as wf:
            voice.synthesize_wav(text, wf, syn_config=cfg)
        data, sr = sf.read(tmp.name, dtype="float32")
    return resample_mono(data, sr, SAMPLE_RATE), SAMPLE_RATE


def encode_ogg(samples: np.ndarray, sr: int, out_ogg: Path) -> None:
    out_ogg.parent.mkdir(parents=True, exist_ok=True)
    sf.write(str(out_ogg), samples, sr, format="OGG", subtype="VORBIS")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--models-dir", required=True, type=Path)
    parser.add_argument("--kenney-dir", required=True, type=Path)
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[2])
    args = parser.parse_args()

    repo = args.repo_root
    voice_root = repo / "assets" / "sounds" / "voice"
    rotor_path = repo / "assets" / "sounds" / "rotor_loop.wav"
    rotor_audio: np.ndarray | None = None
    if rotor_path.exists():
        rdata, rsr = sf.read(str(rotor_path), dtype="float32")
        rotor_audio = resample_mono(rdata, rsr, SAMPLE_RATE)

    loaded: dict[str, PiperVoice] = {}

    def get_voice(name: str) -> PiperVoice:
        if name not in loaded:
            mpath = args.models_dir / MODELS[name]
            if not mpath.exists():
                raise FileNotFoundError(f"Missing Piper model: {mpath}")
            loaded[name] = PiperVoice.load(str(mpath))
        return loaded[name]

    manifest_data: dict[str, dict[str, dict[str, list[str]]]] = {}
    stats_total = 0
    max_dur = 0.0
    min_dur = 99.0
    kenney_used = 0
    piper_used = 0

    for faction, classes in VOICE_LINES.items():
        manifest_data[faction] = {}
        for unit_class, kinds in classes.items():
            manifest_data[faction][unit_class] = {}
            for kind, entries in kinds.items():
                paths: list[str] = []
                for idx, (source_key, payload, gloss) in enumerate(entries, start=1):
                    fname = f"{kind}_{idx:02d}.ogg"
                    out_file = voice_root / faction / unit_class / fname
                    res_path = f"res://assets/sounds/voice/{faction}/{unit_class}/{fname}"
                    seed = abs(hash((faction, unit_class, kind, idx, payload))) % (2**31)

                    if source_key == "kenney":
                        src = args.kenney_dir / payload
                        if not src.exists():
                            raise FileNotFoundError(f"Missing Kenney clip: {src}")
                        raw, rsr = sf.read(str(src), dtype="float32")
                        samples = resample_mono(raw, rsr, SAMPLE_RATE)
                        kenney_used += 1
                    else:
                        voice = get_voice(source_key)
                        # Speed up slightly if raw synthesis exceeds budget so no words get clipped
                        length_scale = 0.92
                        samples, _ = synthesize_piper(voice, payload, unit_class, length_scale)
                        trimmed = trim_silence(samples, SAMPLE_RATE)
                        if len(trimmed) / SAMPLE_RATE > 1.25:
                            samples, _ = synthesize_piper(voice, payload, unit_class, 0.78)
                        piper_used += 1

                    processed = process_clip(
                        samples, SAMPLE_RATE, faction, unit_class, rotor_audio, seed
                    )
                    dur = len(processed) / SAMPLE_RATE
                    if dur >= 1.5:
                        raise RuntimeError(f"{res_path} duration {dur:.3f}s >= 1.5s")
                    encode_ogg(processed, SAMPLE_RATE, out_file)
                    paths.append(res_path)
                    stats_total += 1
                    max_dur = max(max_dur, dur)
                    min_dur = min(min_dur, dur)
                manifest_data[faction][unit_class][kind] = paths
                print(f"  {faction:6s} / {unit_class:8s} / {kind:6s}: {len(paths)} clips")

    json_out = repo / "data" / "audio" / "unit_voice.json"
    json_out.parent.mkdir(parents=True, exist_ok=True)
    payload_json = {
        "version": 1,
        "throttle_select_sec": 1.0,
        "throttle_order_sec": 0.7,
        "factions": manifest_data,
    }
    json_out.write_text(json.dumps(payload_json, indent=2) + "\n", encoding="utf-8")
    print(
        f"\nGenerated {stats_total} voice OGGs "
        f"(Kenney CC0: {kenney_used}, Piper CC0/PD: {piper_used}), "
        f"duration {min_dur:.2f}s..{max_dur:.2f}s -> {json_out}"
    )


if __name__ == "__main__":
    main()
