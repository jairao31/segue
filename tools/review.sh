#!/bin/zsh
# Build from this checkout without installing anything. Never open a real library.
set -eu
cd "${0:A:h:h}"
trial=$(mktemp -d /tmp/segue-review.XXXXXXXX)
echo "Review folder: $trial"
# Optimized, like the installed app: reading waveforms takes many times longer without it.
swift build -c release --scratch-path "$trial/build"
export APP_STORE="$trial/review.store" SEGUE_TOOLS_DIR="$trial/tools" SEGUE_SAVE_DIR="$trial/music"
export SEGUE_STUB_TOOLS=1 APP_SEED=1
if [[ ${1:-} == --check ]]; then export SEGUE_STUDIO_CHECK=1; fi
"$trial/build/release/Segue"
