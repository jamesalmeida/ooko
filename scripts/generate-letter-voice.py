#!/usr/bin/env python3
"""Pre-render Letters coach lines in Ooko's voice (Gemini TTS, voice "Leda").

Letters stays offline: clips are generated once here, checked by a second
Gemini pass (transcript must match, letters said as letter names), then
bundled as AAC in Ooko/Resources/LetterVoice with a manifest the unit tests
compare against LetterCoachLines.allLines.

Usage:
  python3 scripts/generate-letter-voice.py            # render missing/changed clips
  python3 scripts/generate-letter-voice.py --force    # re-render everything
  python3 scripts/generate-letter-voice.py --only great3 introduce_A
  python3 scripts/generate-letter-voice.py --force --since /tmp/start  # resume a stopped --force run

Requests are paced (--rpm per model) and back off on 429s, so a full run
takes a while but doesn't get blocked. A daily-quota 429 stops the run; the
manifest is saved after every clip, so rerunning picks up where it left off.

Keep LINES in sync with LetterCoachLines in Ooko/Features/Letters/LetterRound.swift.
The API key comes from GEMINI_API_KEY or .env.local and is never printed.
"""

import argparse
import base64
import json
import os
import struct
import subprocess
import re
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
import wave
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "Ooko" / "Resources" / "LetterVoice"
MANIFEST = OUT_DIR / "manifest.json"

TTS_MODEL = "gemini-3.8-flash-tts"
CHECK_MODEL = "gemini-3.8-flash"
VOICE = "Leda"  # Same prebuilt voice Talk uses in Gemini Live.
API = "https://generativelanguage.googleapis.com/v1beta/models"

ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
LETTER_NAMES = {
    "A": "ay", "B": "bee", "C": "see", "D": "dee", "E": "ee", "F": "eff",
    "G": "jee", "H": "aitch", "I": "eye", "J": "jay", "K": "kay", "L": "ell",
    "M": "em", "N": "en", "O": "oh", "P": "pee", "Q": "cue", "R": "ar",
    "S": "ess", "T": "tee", "U": "you", "V": "vee", "W": "double-you",
    "X": "ex", "Y": "why", "Z": "zee",
}


DIGITS = "0123456789"


def article(letter):
    return "an" if letter in "AEFHILMNORSX8" else "a"


MILESTONES = [
    "Wow, you really like learning!",
    "You’ve practiced a whole bunch today. You’re really putting in the effort.",
    "You keep going and going. I love how hard you’re working.",
    "Look at all that practice! You’re getting better every time.",
]


def build_lines():
    """clip -> (text, letter or None). Mirrors LetterCoachLines.allLines."""
    lines = {}
    for l in ALPHABET:
        lines[f"introduce_{l}"] = (f"Let’s draw the letter {l}!", l)
        lines[f"guide_{l}"] = (f"Here’s {l}. Trace it with your crayon.", l)
        lines[f"blank_{l}"] = (f"Draw {article(l)} {l} on the page, then tap the check.", l)
        lines[f"practice1_{l}"] = (f"Nice try! Look at the {l} and draw it again.", l)
        lines[f"practice2_{l}"] = (f"Almost! Trace the big {l} with your crayon.", l)
        lines[f"practice3_{l}"] = (f"Keep going — make your {l} match the guide.", l)
        lines[f"great1_{l}"] = (f"You made {article(l)} {l}! You took your time with that one.", l)
        lines[f"great2_{l}"] = (f"Yes! That looks like {article(l)} {l}. Next one!", l)
        # Lowercase rounds: only intro/guide/blank differ; praise/practice clips are shared.
        lo = l.lower()
        lines[f"introduce_lower_{l}"] = (f"Let’s draw lowercase {lo}!", lo)
        lines[f"guide_lower_{l}"] = (f"Here’s lowercase {lo}. Trace it with your crayon.", lo)
        lines[f"blank_lower_{l}"] = (f"Draw lowercase {lo} on the page, then tap the check.", lo)
        # Big + little ("Aa") rounds.
        lines[f"introduce_both_{l}"] = (f"Let’s draw big {l} and little {lo}!", l)
        lines[f"guide_both_{l}"] = (f"Here’s big {l} and little {lo}. Trace them with your crayon.", l)
        lines[f"blank_both_{l}"] = (f"Draw big {l} and little {lo}, then tap the check.", l)
    lines["great3"] = ("You worked hard on that. Ready for the next letter?", None)
    # Number rounds (0–9). Digits read naturally ("three"), so no letter rule.
    for n in DIGITS:
        lines[f"introduce_num_{n}"] = (f"Let’s draw the number {n}!", None)
        lines[f"guide_num_{n}"] = (f"Here’s {n}. Trace it with your crayon.", None)
        lines[f"blank_num_{n}"] = (f"Draw {article(n)} {n} on the page, then tap the check.", None)
        lines[f"practice1_num_{n}"] = (f"Nice try! Look at the {n} and draw it again.", None)
        lines[f"practice2_num_{n}"] = (f"Almost! Trace the {n} with your crayon.", None)
        lines[f"practice3_num_{n}"] = (f"Keep going — make your {n} match the guide.", None)
        lines[f"great1_num_{n}"] = (f"You made {article(n)} {n}! You took your time with that one.", None)
        lines[f"great2_num_{n}"] = (f"Yes! That looks like {article(n)} {n}. Next one!", None)
    lines["great3_num"] = ("You worked hard on that. Ready for the next number?", None)
    # Every few successes, Ooko notices the effort instead (letters and numbers).
    for i, text in enumerate(MILESTONES, 1):
        lines[f"milestone{i}"] = (text, None)
    return lines


_TTS_MODEL = [TTS_MODEL]


def args_tts_model():
    return _TTS_MODEL[0]


def api_key():
    key = os.environ.get("GEMINI_API_KEY", "").strip()
    env = ROOT / ".env.local"
    if not key and env.exists():
        for raw in env.read_text().splitlines():
            line = raw.strip()
            if line.startswith("export "):
                line = line[len("export "):]
            if line.startswith("GEMINI_API_KEY="):
                key = line.split("=", 1)[1].strip().strip("\"'")
    if not key:
        sys.exit("GEMINI_API_KEY missing (env or .env.local).")
    return key


RPM = [8]
_pace_lock = threading.Lock()
_next_slot = {}
_stopped = threading.Event()


class RateLimited(RuntimeError):
    def __init__(self, message, retry_after):
        super().__init__(message)
        self.retry_after = retry_after


class DailyQuota(RuntimeError):
    pass


def pace(model):
    """Space requests to each model evenly across threads (RPM[0] per minute)."""
    with _pace_lock:
        now = time.monotonic()
        slot = max(now, _next_slot.get(model, now))
        _next_slot[model] = slot + 60.0 / RPM[0]
    time.sleep(max(0.0, slot - now))


def post(model, body, key, timeout=90):
    if _stopped.is_set():
        raise DailyQuota("stopped: daily quota already hit")
    pace(model)
    req = urllib.request.Request(
        f"{API}/{model}:generateContent",
        data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json", "x-goog-api-key": key},
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.load(resp)
    except urllib.error.HTTPError as e:
        # Body only — never echo the request (it carries the key header).
        text = e.read().decode(errors="replace")
        if e.code == 429:
            if "PerDay" in text:
                _stopped.set()
                raise DailyQuota(f"daily quota used up for {model}") from None
            delay = re.search(r'"retryDelay":\s*"(\d+)', text)
            raise RateLimited(f"429 on {model}", int(delay.group(1)) if delay else 30) from None
        raise RuntimeError(f"HTTP {e.code}: {text[:200]}") from None


def synthesize(text, letter, key, clip=""):
    notes = (
        "Style: warm and encouraging, like a kind teacher who is genuinely glad to help a "
        "child and talks with them as a real person. A natural, friendly speaking voice with "
        "a smile in it, upbeat but grounded. Never over the top: no squealing, no sing-song, "
        "no exaggerated cheer, no baby talk.\n"
        "Pace: natural and clear, not slow.\n"
        "Say the transcript exactly as written: no added words before or after it (no "
        "\u201cOkay\u201d, \u201cOh\u201d, names or extra praise).\n"
    )
    if clip.startswith("practice"):
        # The calm style alone made "draw it again" sound like an order.
        notes += (
            "This is after a try that didn't quite work: soft, reassuring and on the child's "
            "side, a gentle smile in the voice, like it's no big deal. An easy invitation to "
            "have another go, never firm, corrective or bossy, and the end of the line stays "
            "light and warm, not falling flat.\n"
        )
    if letter:
        notes += (
            f"Pronunciation: the letter {letter.upper()} / {letter.lower()} is always said as its "
            f"letter name “{LETTER_NAMES[letter.upper()]}”, never as a word.\n"
        )
    # Director's-notes layout: the model performs only the TRANSCRIPT section.
    prompt = (
        "# AUDIO PROFILE: Ooko\n"
        "A friendly, easygoing octopus who helps kids practice letters and numbers.\n\n"
        "### DIRECTOR'S NOTES\n" + notes + "\n"
        # Dashes made some TTS models return no audio; a comma reads the same.
        "#### TRANSCRIPT\n" + text.replace(" — ", ", ")
    )
    body = {
        "contents": [{"parts": [{"text": prompt}]}],
        "generationConfig": {
            "responseModalities": ["AUDIO"],
            "speechConfig": {"voiceConfig": {"prebuiltVoiceConfig": {"voiceName": VOICE}}},
        },
    }
    resp = post(args_tts_model(), body, key)
    inline = resp["candidates"][0]["content"]["parts"][0]["inlineData"]
    data = base64.b64decode(inline["data"])
    mime = inline.get("mimeType", "")
    if "wav" in mime:
        return data
    # Raw L16 PCM → wrap as WAV.
    rate = 24000
    for piece in mime.split(";"):
        if piece.strip().startswith("rate="):
            rate = int(piece.split("=")[1])
    return pcm_to_wav(data, rate)


def pcm_to_wav(pcm, rate):
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tmp:
        path = tmp.name
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(pcm)
    data = Path(path).read_bytes()
    os.unlink(path)
    return data


def trim_silence(wav_bytes, threshold=500, pad_ms=60):
    """Cut leading/trailing near-silence so the kid hears Ooko right away."""
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tmp:
        tmp.write(wav_bytes)
        src = tmp.name
    with wave.open(src, "rb") as r:
        params = r.getparams()
        frames = r.readframes(r.getnframes())
    os.unlink(src)
    if params.sampwidth != 2 or params.nchannels != 1:
        return wav_bytes, params.nframes / params.framerate
    count = len(frames) // 2
    samples = struct.unpack(f"<{count}h", frames)
    loud = [i for i, s in enumerate(samples) if abs(s) > threshold]
    if not loud:
        return wav_bytes, count / params.framerate
    pad = int(params.framerate * pad_ms / 1000)
    start, end = max(0, loud[0] - pad), min(count, loud[-1] + pad)
    trimmed = frames[start * 2:end * 2]
    return pcm_to_wav(trimmed, params.framerate), (end - start) / params.framerate


def check(wav_bytes, text, letter, key):
    letter_rule = (
        f'"letter_ok": true only if every standalone letter "{letter.upper()}" or "{letter.lower()}" is said as the letter name “{LETTER_NAMES[letter.upper()]}” '
        "(not as a word or sound)."
        if letter else '"letter_ok": true.'
    )
    prompt = (
        "You are checking a recorded voice line for a kids app.\n"
        f"Expected line: {text}\n"
        "Return JSON with keys: transcript (what is spoken), "
        '"exact": true only if the spoken words match the expected line (ignore punctuation/case; '
        'a digit and its number word are the same, e.g. 3 = three) '
        "with no extra or missing words, " + letter_rule
    )
    body = {
        "contents": [{"parts": [
            {"inlineData": {"mimeType": "audio/wav", "data": base64.b64encode(wav_bytes).decode()}},
            {"text": prompt},
        ]}],
        "generationConfig": {"responseMimeType": "application/json", "temperature": 0},
    }
    resp = post(CHECK_MODEL, body, key)
    raw = resp["candidates"][0]["content"]["parts"][0]["text"]
    verdict = json.loads(raw)
    if isinstance(verdict, list):
        verdict = verdict[0]
    return verdict


def to_m4a(wav_bytes, dest):
    with tempfile.TemporaryDirectory() as tmp:
        src = Path(tmp) / "in.wav"
        src.write_bytes(wav_bytes)
        subprocess.run(
            ["afconvert", "-f", "m4af", "-d", "aac", "-b", "64000", str(src), str(dest)],
            check=True, capture_output=True,
        )


def render(clip, text, letter, key, attempts=4):
    last = "no attempt"
    attempt = 0
    rate_waits = 0
    while attempt < attempts:
        attempt += 1
        try:
            wav_bytes, seconds = trim_silence(synthesize(text, letter, key, clip))
            if seconds > max(6.0, len(text.split()) * 0.75):
                last = f"too long ({seconds:.1f}s) — likely read extra text"
                continue
            verdict = check(wav_bytes, text, letter, key)
            if verdict.get("exact") and verdict.get("letter_ok"):
                to_m4a(wav_bytes, OUT_DIR / f"{clip}.m4a")
                return clip, True, f"{seconds:.1f}s (attempt {attempt})"
            last = f"check failed: {verdict}"
        except DailyQuota as e:
            return clip, False, str(e)
        except RateLimited as e:
            # Not the clip's fault: wait it out without using up an attempt.
            last = str(e)
            rate_waits += 1
            if rate_waits > 6:
                break
            attempt -= 1
            time.sleep(e.retry_after + 5)
        except Exception as e:  # noqa: BLE001 — report and retry
            last = str(e)
            time.sleep(2 * attempt)
    return clip, False, last


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--only", nargs="*")
    parser.add_argument("--workers", type=int, default=1)
    parser.add_argument("--rpm", type=int, default=8,
                        help="Requests per minute per model (TTS and check are paced separately).")
    parser.add_argument("--since", type=Path,
                        help="With --force: skip clips written after this file's mtime (resume).")
    parser.add_argument("--tts-model", default=TTS_MODEL,
                        help="Override when the default model hits its daily quota (same Leda voice).")
    args = parser.parse_args()
    _TTS_MODEL[0] = args.tts_model
    RPM[0] = max(1, args.rpm)
    since = args.since.stat().st_mtime if args.since else None

    key = api_key()
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    lines = build_lines()
    old = json.loads(MANIFEST.read_text()) if MANIFEST.exists() else {}

    manifest = {c: t for c, t in old.items() if c in lines}
    todo = []
    for clip, (text, letter) in lines.items():
        if args.only and clip not in args.only:
            continue
        path = OUT_DIR / f"{clip}.m4a"
        exists = path.exists()
        if since is not None and exists and path.stat().st_mtime > since:
            manifest[clip] = text  # Rendered (and checked) by the run being resumed.
            continue
        if args.force or args.only or not exists or old.get(clip) != text:
            todo.append((clip, text, letter))

    def save_manifest():
        MANIFEST.write_text(json.dumps(dict(sorted(manifest.items())), indent=2, ensure_ascii=False) + "\n")

    print(f"{len(lines)} lines, {len(todo)} to render with {args.tts_model}/{VOICE} at {RPM[0]} rpm")
    failures = []
    with ThreadPoolExecutor(max_workers=args.workers) as pool:
        futures = [pool.submit(render, c, t, l, key) for c, t, l in todo]
        for done, fut in enumerate(as_completed(futures), 1):
            clip, ok, note = fut.result()
            print(f"[{done}/{len(todo)}] {'ok ' if ok else 'FAIL'} {clip}: {note}", flush=True)
            if ok:
                manifest[clip] = lines[clip][0]
            else:
                failures.append(clip)
                manifest.pop(clip, None)
            save_manifest()

    # Drop clips for lines that no longer exist.
    for path in OUT_DIR.glob("*.m4a"):
        if path.stem not in lines:
            path.unlink()
    save_manifest()

    if failures:
        print(f"{len(failures)} failed: {' '.join(sorted(failures))}")
        if _stopped.is_set():
            print("Stopped on the daily quota; rerun the same command tomorrow to finish.")
        sys.exit(1)
    print("All clips rendered and checked.")


if __name__ == "__main__":
    main()
