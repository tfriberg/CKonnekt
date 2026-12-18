#!/bin/zsh
# Prints the colors in a part of a picture, and the contrast between the
# text and the paper behind it.
# Usage: tools/pixel.sh <image> [x y w h]
#
# This is how a contrast question gets answered: the numbers come back as
# text, so no picture ever has to be read into the model. The provider
# accepts at most 8 images in one prompt, and that limit has stopped work
# over and over.
set -euo pipefail
here=${0:A:h}
if [ $# -eq 0 ]; then
  echo "usage: tools/pixel.sh <image> [x y w h]" >&2
  exit 2
fi
exec swift "$here/pixel.swift" "$@"
