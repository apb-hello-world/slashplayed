#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
for pair in windows:Windows turn:Turn bags:Bags settings:Core minimap:Minimap cooldown:Actions save:Save chat:Chat; do
    luajit "addon/test/mobile/test_mobile_addon_${pair%:*}.lua" "addon/WolkaraRoue/${pair#*:}.lua"
done
