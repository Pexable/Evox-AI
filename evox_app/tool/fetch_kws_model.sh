#!/usr/bin/env bash
# Downloads the small offline wake-word model (about 10 MB) into assets/kws during the CI build.
# It never fails the build: without the model the app falls back to the phone's speech recognizer.
cd "$(dirname "$0")/.." || exit 0
NAME=sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01
URL="https://github.com/k2-fsa/sherpa-onnx/releases/download/kws-models/$NAME.tar.bz2"
TMP=$(mktemp -d)
set +e
(
  set -e
  curl -fsSL "$URL" -o "$TMP/m.tar.bz2"
  tar -xjf "$TMP/m.tar.bz2" -C "$TMP"
  SRC="$TMP/$NAME"
  pick() { ls "$SRC"/$1 2>/dev/null | grep -v int8 | head -n1; }
  cp "$(pick 'encoder-*.onnx')" assets/kws/encoder.onnx
  cp "$(pick 'decoder-*.onnx')" assets/kws/decoder.onnx
  cp "$(pick 'joiner-*.onnx')" assets/kws/joiner.onnx
  cp "$SRC/tokens.txt" assets/kws/tokens.txt
  pip install --quiet sherpa-onnx
  # Several spellings/pronunciations of the name. ":" = boost, "#" = trigger threshold.
  printf 'EVOX :2.0 #0.2\nEVO X :2.0 #0.2\nEE VOX :2.0 #0.2\nEVOCS :2.0 #0.2\n' > "$TMP/words.txt"
  sherpa-onnx-cli text2token --tokens "$SRC/tokens.txt" --tokens-type bpe \
    --bpe-model "$SRC/bpe.model" "$TMP/words.txt" assets/kws/keywords.txt
  test -s assets/kws/keywords.txt
  echo "Wake-word model ready:"; ls -l assets/kws; cat assets/kws/keywords.txt
)
if [ $? -ne 0 ]; then
  echo "WARNING: wake-word model not prepared; the app will use the speech-recognizer wake word."
  rm -f assets/kws/*.onnx assets/kws/tokens.txt assets/kws/keywords.txt
fi
rm -rf "$TMP"
exit 0
