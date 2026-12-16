#!/bin/zsh
# Renders the menu bar item in every state, on a light and a dark menu bar, to build/render/icons.png.
set -e
setopt extended_glob
cd "${0:A:h}/.."
source tools/build.sh render-icons.swift
"$BIN" build/render
