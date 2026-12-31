#!/usr/bin/env python3
"""Write a dark KDE colour scheme (Breeze Dark) to ~/.config/kdeglobals.

KDE/Qt applications (dolphin, konsole, ...) read their colours from
kdeglobals, so this is what makes them dark instead of the light default.
"""
import os
import re

PATH = os.path.expanduser("~/.config/kdeglobals")

# Breeze Dark palette
COLORS = {
    "Background": "31,30,40",
    "BackgroundNormal": "31,30,40",
    "BackgroundActive": "44,43,54",
    "BackgroundInactive": "38,37,46",
    "Foreground": "205,214,244",
    "ForegroundNormal": "205,214,244",
    "ForegroundActive": "255,255,255",
    "ForegroundInactive": "166,173,200",
    "DecorationBackground": "49,48,59",
    "DecorationBackgroundNormal": "49,48,59",
    "DecorationBackgroundActive": "69,66,86",
    "DecorationBackgroundInactive": "45,44,54",
    "DecorationForeground": "205,214,244",
    "DecorationForegroundNormal": "205,214,244",
    "DecorationForegroundActive": "255,255,255",
    "DecorationForegroundInactive": "166,173,200",
    "SelectionBackground": "69,66,86",
    "SelectionBackgroundNormal": "69,66,86",
    "SelectionBackgroundActive": "72,71,88",
    "SelectionBackgroundInactive": "69,66,86",
    "SelectionForeground": "255,255,255",
    "SelectionForegroundNormal": "255,255,255",
    "SelectionForegroundActive": "255,255,255",
    "SelectionForegroundInactive": "166,173,200",
    "PlaceholderText": "127,132,156",
    "PlaceholderTextNormal": "127,132,156",
    "PlaceholderTextActive": "127,132,156",
    "PlaceholderTextInactive": "127,132,156",
    "ViewBackground": "27,26,33",
    "ViewBackgroundNormal": "27,26,33",
    "ViewBackgroundActive": "36,35,44",
    "ViewBackgroundInactive": "36,35,44",
    "ViewForeground": "205,214,244",
    "ViewForegroundNormal": "205,214,244",
    "ViewForegroundActive": "255,255,255",
    "ViewForegroundInactive": "166,173,200",
}

os.makedirs(os.path.dirname(PATH), exist_ok=True)
text = ""
if os.path.exists(PATH):
    with open(PATH, "r", encoding="utf-8") as f:
        text = f.read()

header = "[KDE]\n"
if "[KDE]" not in text:
    text = header + text
else:
    text = re.sub(r"\[KDE\]\n(?:[^\[\n]*\n)*", "[KDE]\n", text, count=1)

section = "\n[Colors:Window]\n" + "".join(f"{k}={v}\n" for k, v in COLORS.items())
section += "\n[Colors:View]\n" + "".join(f"{k}={v}\n" for k, v in COLORS.items() if k.startswith("View"))
section += "\n[Colors:WindowText]\n" + "".join(f"{k}={v}\n" for k, v in COLORS.items() if k.startswith("Foreground"))
section += "\n[General]\nColorScheme=BreezeDark\n"

# replace any existing colour sections
text = re.sub(r"\n\[Colors:(Window|View|WindowText)\]\n(?:[^\[\n]*\n)*", "", text)
text = re.sub(r"(\[General\]\n(?:[^\[\n]*\n)*?ColorScheme=)[^\n]*\n", r"\1BreezeDark\n", text)

# append the new sections at the end
text = text.rstrip("\n") + "\n" + section

with open(PATH, "w", encoding="utf-8") as f:
    f.write(text)

print(f"wrote {PATH}")
