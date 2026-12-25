#!/usr/bin/env python3
"""
Whisper transcription server.
POST /transcribe  — multipart file "audio" (wav/m4a/raw f32le 16kHz)
GET  /health      — liveness check
"""

import io
import logging
import struct
import sys
import time
import wave
from pathlib import Path

import mlx_whisper
import numpy as np
from fastapi import FastAPI, File, UploadFile
from fastapi.responses import JSONResponse
from mlx_whisper.tokenizer import LANGUAGES

import replacements

MODEL_REPO = "mlx-community/whisper-large-v3-mlx"
SAMPLE_RATE = 16000
LANG_FILE = Path(__file__).resolve().parent.parent / ".vibe.lang"

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s")
log = logging.getLogger(__name__)

app = FastAPI()

log.info(f"Loading model {MODEL_REPO} …")
# Warm-up: загружаем модель при старте, а не при первом запросе
_dummy = np.zeros(SAMPLE_RATE, dtype=np.float32)
mlx_whisper.transcribe(_dummy, path_or_hf_repo=MODEL_REPO, verbose=False)
log.info("Model ready.")


def _language():
    """Language set by `vibe lang`, read per request; None means auto-detect."""
    try:
        code = LANG_FILE.read_text().strip()
    except FileNotFoundError:
        return None
    return code if code in LANGUAGES else None


def _to_float32(data: bytes, content_type: str) -> np.ndarray:
    """Convert uploaded bytes → float32 numpy array at 16 kHz."""
    if content_type in ("audio/wav", "audio/wave", "audio/x-wav") or data[:4] == b"RIFF":
        with wave.open(io.BytesIO(data)) as wf:
            raw = wf.readframes(wf.getnframes())
            sw = wf.getsampwidth()
            if sw == 2:
                audio = np.frombuffer(raw, dtype=np.int16).astype(np.float32) / 32768.0
            elif sw == 4:
                audio = np.frombuffer(raw, dtype=np.int32).astype(np.float32) / 2147483648.0
            else:
                audio = np.frombuffer(raw, dtype=np.float32)
    else:
        # raw f32le
        audio = np.frombuffer(data, dtype=np.float32)
    return audio


@app.get("/health")
def health():
    return {"status": "ok"}


@app.post("/transcribe")
async def transcribe(audio: UploadFile = File(...)):
    data = await audio.read()
    if not data:
        return JSONResponse({"text": ""}, status_code=400)

    try:
        arr = _to_float32(data, audio.content_type or "")
    except Exception as e:
        log.error(f"decode error: {e}")
        return JSONResponse({"error": str(e)}, status_code=422)

    if len(arr) < SAMPLE_RATE * 0.2:
        return JSONResponse({"text": ""})

    started = time.monotonic()
    result = mlx_whisper.transcribe(
        arr,
        path_or_hf_repo=MODEL_REPO,
        language=_language(),
        verbose=False,
    )
    text = (result.get("text") or "").strip()
    # Never log the text itself: dictation can be private.
    log.info(f"transcribed chars={len(text)} audio={len(arr) / SAMPLE_RATE:.1f}s took={time.monotonic() - started:.2f}s")
    try:
        text = replacements.apply(text, replacements.load())
    except Exception as e:
        log.error(f"replacements skipped: {type(e).__name__}")
    return {"text": text}


if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="127.0.0.1", port=8765, log_level="warning")
