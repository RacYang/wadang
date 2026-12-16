#!/bin/zsh
# Renders the panel in every state, light and dark, to build/render/: panel.png (the states),
# panel-open.png (the lists a click opens) and panel-fewer.png (fewer modules).
set -e
setopt extended_glob
cd "${0:A:h}/.."
source tools/build.sh render-panel.swift
"$BIN" build/render
