#!/bin/bash
# Convenience wrapper — use `vibe` if installed globally, otherwise run directly.
exec "$(dirname "$0")/vibe" "$@"
