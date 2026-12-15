#!/bin/zsh
# Renders the panel in every state, light and dark, to build/render/: panel.png (the three
# arrangements), panel-battery.png, panel-clock.png, panel-quota.png (each circle's states, in the
# middle and on the sides), panel-open.png (what a click opens, and fewer modules) and panel-pulse.png.
set -e
setopt extended_glob
cd "${0:A:h}/.."
source tools/build.sh render-panel.swift
"$BIN" build/render
