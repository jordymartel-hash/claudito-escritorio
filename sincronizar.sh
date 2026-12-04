#!/usr/bin/env bash
# Copia el Claudito de ~/dotfiles/quickshell (fuente única) a la app de escritorio.
set -euo pipefail
origen="${1:-$HOME/dotfiles/quickshell}"
destino="$(cd "$(dirname "$0")" && pwd)/qml"
for f in Pet.qml Buddy.qml PixelTree.qml; do
    cp "$origen/$f" "$destino/$f"
done
echo "copiados Pet, Buddy y PixelTree desde $origen"
