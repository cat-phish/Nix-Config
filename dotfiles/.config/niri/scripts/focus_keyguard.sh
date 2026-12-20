#!/bin/bash

WINDOW_ID=$(niri msg --json windows | jq -r 'first(.[] | select(.app_id == "com.artemchep.keyguard" or .app_id == "com-artemchep-keyguard-MainKt" or .title == "Keyguard") | .id) // empty')

if [ -n "$WINDOW_ID" ]; then
    niri msg action focus-window --id "$WINDOW_ID"
else
    flatpak run com.artemchep.keyguard &
fi
