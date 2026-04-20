# whispr

Push-to-talk voice transcription for macOS. Hold **Fn** to record, release to paste transcribed text at the cursor.

Powered by [mlx-whisper](https://github.com/ml-explore/mlx-examples/tree/main/whisper) — runs fully local on Apple Silicon.

## Requirements

- macOS 13+
- Apple Silicon (M1/M2/M3)
- Python 3.9+
- Xcode Command Line Tools (`xcode-select --install`)

## Installation

**1. Clone the repo**

```bash
git clone git@github.com:pogorelov/whispr.git
cd whispr
```

**2. Install Python dependencies**

```bash
pip3 install -r server/requirements.txt
```

**3. Build the Swift app**

```bash
cd VoiceInput && swift build -c release && cd ..
```

**4. Install the `vibe` command globally**

```bash
ln -sf "$PWD/vibe" ~/.local/bin/vibe
```

Make sure `~/.local/bin` is in your PATH. Add to `~/.zshrc` if needed:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

**5. Grant permissions**

- **Accessibility:** System Settings → Privacy & Security → Accessibility → enable Terminal
- **Microphone:** will be requested automatically on first run

## Usage

```bash
vibe          # start in background
vibe stop     # stop
vibe status   # check if running
```

Once running, hold **Fn** anywhere to record — the mic icon appears in the menu bar. Release to transcribe and paste.

## How it works

- `vibe` starts a local Python HTTP server (`server/server.py`) serving Whisper via mlx
- The Swift app (`VoiceInput`) listens for the Fn key via CGEventTap
- On release, the WAV recording is sent to `http://127.0.0.1:8765/transcribe`
- The transcribed text is pasted via Cmd+V at the current cursor position

## Logs

```bash
tail -f .vibe-server.log   # Whisper server
tail -f .vibe-app.log      # Swift app
```

