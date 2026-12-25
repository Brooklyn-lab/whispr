# whispr

Push-to-talk voice transcription for macOS. Hold **Fn** to record, release to paste transcribed text at the cursor.

Powered by [mlx-whisper](https://github.com/ml-explore/mlx-examples/tree/main/whisper) — runs fully local on Apple Silicon.

The first start downloads the `whisper-large-v3` model (about 3 GB). For faster but less accurate transcription, set `MODEL_REPO` in `server/server.py` to `mlx-community/whisper-large-v3-turbo`.

## Requirements

- macOS 13+
- Apple Silicon (M1/M2/M3)
- Python 3.9+
- Xcode Command Line Tools (`xcode-select --install`)

## Installation

**1. Clone the repo**

```bash
git clone git@github.com:Brooklyn-lab/whispr.git
cd whispr
```

**2. Install Python dependencies**

```bash
pip3 install -r server/requirements.txt
```

**3. Build the Swift app**

```bash
./build-app.sh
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

Run `vibe` once, then enable **VoiceInput** (not Terminal) in System Settings → Privacy & Security:

- **Input Monitoring:** to detect the Fn key
- **System & App Protection Override** (macOS 27.3+; **Accessibility** on earlier versions): to paste with Cmd+V. Click **+** and add `VoiceInput/.build/VoiceInput.app`. Choose specific apps to dictate into, or allow the override for all apps.
- **Microphone:** requested automatically on first run

Then restart with `vibe stop && vibe`.

By default the app is ad-hoc signed, so macOS drops these permissions after every rebuild. To keep them, run `./create-signing-cert.sh` once before granting permissions: it creates a self-signed certificate that `build-app.sh` then uses. If macOS asks whether `codesign` may use the key, choose **Always Allow**. To use your own certificate, set `VIBE_SIGN_ID` to its name.

## Usage

```bash
vibe          # start in background
vibe stop     # stop
vibe status   # check if running
vibe autostart on   # start at login ("off" to disable)
vibe lang uk  # always transcribe as Ukrainian (any Whisper code; "auto" to detect)
```

If Whisper keeps getting a word wrong, add a replacement. It applies from the next phrase, to that exact form of the word:

```bash
vibe fix "конік" "коміт"   # add or change
vibe fix                   # list
vibe fix -d "конік"        # delete
```

Once running, hold **Fn** anywhere to record — the mic icon appears in the menu bar. Release to transcribe and paste.

## How it works

- `vibe` starts a local Python HTTP server (`server/server.py`) serving Whisper via mlx
- The Swift app (`VoiceInput`) listens for the Fn key via CGEventTap
- On release, the WAV recording is sent to `http://127.0.0.1:8765/transcribe`
- The transcribed text is pasted via Cmd+V at the current cursor position, then the previous clipboard contents are restored
- Presses shorter than 0.3 s are ignored

## Logs

```bash
tail -f .vibe-server.log   # Whisper server
tail -f .vibe-app.log      # Swift app
```

The logs never contain the transcribed text. Versions before this change wrote the first 80 characters of each phrase to `.vibe-server.log`; clear it with `: > .vibe-server.log`.

