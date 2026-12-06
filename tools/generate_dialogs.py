#!/usr/bin/env python3
"""Legacy edge-tts batch voice-over generator (superseded by ~/dev/tools/tts-kit/voice.py).

Reads canonical dialog lines directly from scripts/rules/dialog_rules.gd,
normalizes UI tags / stress-prone words strictly for speech synthesis, generates
distinct 6-speaker performances via Microsoft Edge Neural TTS, applies ffmpeg PSS
radio filtering (plus optional M4/M5 jam static), and exports compact .ogg
assets into assets/audio/dialogs/.

Primary local Russian TTS pipeline:
    ~/dev/tools/tts-kit/.venv/bin/python ~/dev/tools/tts-kit/voice.py --game . --out assets/audio/dialogs --force --clean
"""

from __future__ import annotations

import argparse
import asyncio
import os
import re
import subprocess
import tempfile
import time
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DIALOG_RULES_PATH = ROOT / "scripts" / "rules" / "dialog_rules.gd"
OUTPUT_DIR = ROOT / "assets" / "audio" / "dialogs"


@dataclass(frozen=True)
class VoiceProfile:
    voice: str
    rate: str
    pitch: str
    highpass_hz: int
    lowpass_hz: int
    ptt_freq_hz: int


VOICE_PROFILES: dict[str, VoiceProfile] = {
    "rhonda": VoiceProfile("ru-RU-SvetlanaNeural", "+8%", "+2Hz", 360, 3200, 1480),
    "badger": VoiceProfile("ru-RU-DmitryNeural", "+2%", "-2Hz", 290, 3150, 1320),
    "earl": VoiceProfile("en-US-BrianMultilingualNeural", "-4%", "-6Hz", 260, 2900, 980),
    "val": VoiceProfile("en-AU-WilliamMultilingualNeural", "+4%", "+2Hz", 340, 3100, 1180),
    "tech": VoiceProfile("en-US-AndrewMultilingualNeural", "+10%", "+5Hz", 420, 3400, 1680),
    "geotec_agent": VoiceProfile("it-IT-GiuseppeMultilingualNeural", "-6%", "-8Hz", 240, 2800, 760),
}

# Exact audio-only replacements preserving on-screen text in DialogPanel.
PHRASE_OVERRIDES: dict[str, str] = {
    "а наш сейсмограф зашкаливает": "а наш сейсмодатчик просто рвётся в красную зону",
    "([Enter] — к экрану победы)": "",
    "повалeнных опор ЛЭП": "поваленных опор электропередачи",
    "повалённых опор ЛЭП": "поваленных опор электропередачи",
    "поваленных опор ЛЭП": "поваленных опор электропередачи",
    "удерживай [E] для закладки заряда": "удерживай кнопку действия для закладки заряда",
    "Заложи ОБА заряда [E] в каньоне": "Заложи оба заряда в каньоне",
    "термобарический заряд [E]": "термобарический заряд",
    "вибро-приманок [G],": "виброприманок,",
    "вибро-колышек [G]": "виброколышек",
    "вибро-колышком [G]": "виброколышком",
    "вибро-приманку [G]": "виброприманку",
    "выманивай на рывке [Shift]": "выманивай на ускорении",
    "рывок [Shift]": "ускорение",
    "и карте [M]": "и тактической карте",
    "(+50% урона)": ", плюс пятьдесят процентов к урону,",
    "(+50 ОЗ, -35% по урону)": ", это плюс пятьдесят к броне и минус тридцать пять процентов по урону",
    "подлатаемся до 150": "подлатаемся до ста пятидесяти",
    "урон турели x2.0": "урон турели вдвое выше",
    "на 25% быстрее": "на двадцать пять процентов быстрее",
    "на 9 секунд": "на девять секунд",
    "9 секунд до детонации": "Девять секунд до детонации",
    "Броня 100%": "Броня на сто процентов",
    "на 100%": "на сто процентов",
    "«ГеоТек»": "Геотэк",
    "ГеоТек": "Геотэк",
    "PSS": "Пи Эс Эс",
    "био-активность": "биоактивность",
    "титано-композита": "титанокомпозита",
    "сейсмоглушилку": "глушилку сигнала",
    "сейсмогенератор": "глушильный генератор",
    "Сейсмогенератор": "Глушильный генератор",
    "сейсмоударов": "подземных толчков",
    "глубинный сейсмопласт": "глубинный пласт",
    "сейсмопласт": "глубинный пласт",
}


@dataclass(frozen=True)
class DialogLine:
    clip_id: str
    speaker: str
    screen_text: str
    jammed: bool


def parse_dialog_lines(rules_path: Path) -> list[DialogLine]:
    src = rules_path.read_text(encoding="utf-8")
    raw_match = re.search(r"const RAW_BEATS := \{(.*?)\n\}", src, re.DOTALL)
    if not raw_match:
        raise RuntimeError(f"Could not find RAW_BEATS in {rules_path}")
    body = raw_match.group(1)

    beat_re = re.compile(r'"([a-z0-9_]+)":\s*\[(.*?)\n\t\],', re.DOTALL)
    row_re = re.compile(r'\[\s*"([^"]+)"\s*,\s*"((?:[^"\\]|\\.)*)"\s*\]')
    lines: list[DialogLine] = []
    for beat_m in beat_re.finditer(body):
        beat_id = beat_m.group(1)
        beat_block = beat_m.group(2)
        for idx, row_m in enumerate(row_re.finditer(beat_block)):
            speaker = row_m.group(1)
            screen_text = row_m.group(2).replace('\\"', '"')
            jammed = (beat_id == "m4_victory" and idx == 2) or beat_id in {"m5_arrival", "m5_start"}
            lines.append(DialogLine(f"{beat_id}_{idx:02d}", speaker, screen_text, jammed))
    return lines


def normalize_for_speech(text: str) -> str:
    out = text
    for old, new in PHRASE_OVERRIDES.items():
        out = out.replace(old, new)
    out = re.sub(r"\[[^\]]+\]", "", out)
    out = out.replace("—", ", ")
    out = out.replace("…", "...")
    out = re.sub(r"\s+([,.!?])", r"\1", out)
    out = re.sub(r"\s{2,}", " ", out)
    return out.strip()


async def synthesize_mp3(text: str, profile: VoiceProfile, out_mp3: Path) -> None:
    import edge_tts

    delays = (1.5, 3.0, 6.0, 10.0)
    last_err: Exception | None = None
    for attempt in range(len(delays) + 1):
        try:
            comm = edge_tts.Communicate(
                text,
                profile.voice,
                rate=profile.rate,
                pitch=profile.pitch,
            )
            await comm.save(str(out_mp3))
            return
        except Exception as err:  # noqa: BLE001 - retry transient websocket drops
            last_err = err
            if attempt < len(delays):
                await asyncio.sleep(delays[attempt])
    assert last_err is not None
    raise last_err


def apply_radio_filter(in_mp3: Path, out_ogg: Path, profile: VoiceProfile, jammed: bool) -> None:
    # Subtle 40ms PTT radio squelch chirp followed by voice bandpass + optional M5 jammer static.
    base_af = (
        f"highpass=f={profile.highpass_hz},"
        f"lowpass=f={profile.lowpass_hz},"
        "acompressor=threshold=-18dB:ratio=4:attack=5:release=60,"
        "volume=1.55"
    )
    if jammed:
        filter_complex = (
            f"aevalsrc=0.045*sin(2*PI*{profile.ptt_freq_hz}*t)+0.015*(random(0)-0.5):d=0.032:s=24000[chirp];"
            f"[0:a]{base_af}[vox];"
            "anoisesrc=color=pink:amplitude=0.022:r=24000[static];"
            "[vox][static]amix=inputs=2:duration=first:normalize=0[jamvox];"
            "[chirp][jamvox]concat=n=2:v=0:a=1[out]"
        )
    else:
        filter_complex = (
            f"aevalsrc=0.040*sin(2*PI*{profile.ptt_freq_hz}*t)+0.010*(random(0)-0.5):d=0.028:s=24000[chirp];"
            f"[0:a]{base_af}[vox];"
            "[chirp][vox]concat=n=2:v=0:a=1[out]"
        )
    cmd = [
        "ffmpeg",
        "-y",
        "-loglevel",
        "error",
        "-i",
        str(in_mp3),
        "-filter_complex",
        filter_complex,
        "-map",
        "[out]",
        "-c:a",
        "libvorbis",
        "-q:a",
        "4",
        str(out_ogg),
    ]
    subprocess.run(cmd, check=True)


async def generate_all(lines: list[DialogLine], force: bool) -> None:
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    total = len(lines)
    with tempfile.TemporaryDirectory() as tmpdir:
        tmp = Path(tmpdir)
        for idx, line in enumerate(lines, start=1):
            out_ogg = OUTPUT_DIR / f"{line.clip_id}.ogg"
            if out_ogg.exists() and not force:
                print(f"[{idx:02d}/{total}] SKIP {line.clip_id}.ogg (exists)")
                continue
            profile = VOICE_PROFILES[line.speaker]
            spoken = normalize_for_speech(line.screen_text)
            raw_mp3 = tmp / f"{line.clip_id}.mp3"
            t0 = time.time()
            await synthesize_mp3(spoken, profile, raw_mp3)
            apply_radio_filter(raw_mp3, out_ogg, profile, line.jammed)
            kb = os.path.getsize(out_ogg) / 1024.0
            print(f"[{idx:02d}/{total}] OK   {line.clip_id}.ogg ({kb:.1f} KB, {time.time() - t0:.2f}s)")
            await asyncio.sleep(0.75)


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate Russian PSS radio dialog OGG clips.")
    parser.add_argument("--force", action="store_true", help="Regenerate existing .ogg files.")
    parser.add_argument("--dry-run", action="store_true", help="Print normalized speech strings only.")
    args = parser.parse_args()

    lines = parse_dialog_lines(DIALOG_RULES_PATH)
    print(f"Parsed {len(lines)} lines from {DIALOG_RULES_PATH.relative_to(ROOT)}")
    if args.dry_run:
        for ln in lines:
            print(f"{ln.clip_id} [{ln.speaker}{'|jam' if ln.jammed else ''}]: {normalize_for_speech(ln.screen_text)}")
        return

    asyncio.run(generate_all(lines, args.force))


if __name__ == "__main__":
    main()
