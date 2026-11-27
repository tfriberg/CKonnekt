#!/bin/zsh
# Prints the text in a picture, with the box each line was found in.
# Usage: tools/ocr.sh <image>...
#
# This is how a screenshot gets looked at: the text comes back as text, so no
# picture ever has to be read into the model. The provider accepts at most 8
# images in one prompt, and that limit has stopped work over and over.
set -euo pipefail
here=${0:A:h}
if [ $# -eq 0 ]; then
  echo "usage: tools/ocr.sh <image>..." >&2
  exit 2
fi
exec swift "$here/ocr.swift" "$@"
