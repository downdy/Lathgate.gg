# Lathgate.gg

A lightweight personal website, local network (LAN) hub, and Discord-integrated OBS stream alert server.

## Overview
Lathgate.gg combines a single-file web frontend with built-in themes, a shared guestbook, casual games, and a PowerShell system tray backend that handles Discord chat commands and OBS browser overlays.

## Key Components
* **Frontend (`lathgategg.htm`):** Single-file web interface featuring custom SVG icons, local theme storage, and interactive guestbook/games.
* **Stream Overlay (`overlay.html`):** Transparent OBS browser source responding to Discord triggers.
* **Backend Server (`tray-server.ps1`):** PowerShell HTTP listener and Discord Gateway bot running via Windows system tray.

## Quick Setup Summary
1. **Discord Bot:** Configure application token and intents, then add the token to `tray-server.ps1`.
2. **Network & Port 80:** Set Windows network to Private, reserve Port 80 via `netsh`, and configure mDNS/Bonjour.
3. **Launch:** Run `Start lathgate.bat` to initiate the system tray server and access `http://lathgate.local`.
