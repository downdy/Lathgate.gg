# Lathgate.gg

A lightweight personal website, local network (LAN) hub, and Discord-integrated OBS stream alert server running on **Port 8080**.

## Overview
Lathgate.gg combines a single-file web frontend (`lathgategg.htm`) with a zero-dependency PowerShell system tray backend (`tray-server.ps1`). It hosts LAN utilities, casual multiplayer games, and a real-time Discord chat listener for OBS browser source alerts.

## Features
* **Frontend & Themes (`lathgategg.htm`):** Single-file web app with custom SVG icons, 6 built-in themes, custom color overrides, and per-device `localStorage` persistence.
* **LAN Hub & Games:** Shared LAN Guestbook, LAN Clipboard, LAN File Share (up to 50 MB), Snake, Reaction Timer, and 2-player LAN Tic-Tac-Toe, with 3-way synced usernames across Guestbook, Games, and Stream Alerts.
* **8-Bit Audio & Mobile Controls:** Built-in Web Audio API chiptune sound effects for Snake (move, coin chime, and game-over tones), a persistent **8-Bit Sound Effects** mute toggle in Settings, and touch swipe controls on the Snake canvas alongside D-pad buttons.
* **Stream Alerts (`overlay.html`):** Transparent OBS browser source triggered by `!hydrate` and `!stretch` in Discord or manually from Dev Tools and the system tray.
* **Discord Channel Lock & Persistent Cooldowns:** Restricts chat triggers to a specific Discord Channel ID (or listens across all channels when left blank) and saves cooldown and channel settings to `alerts.json`.
* **Host-Controlled Device Access:** Lets the host PC approve or revoke which LAN devices can unlock Dev Tools (`access.json`), even if they know the PIN.

## File Structure
* `lathgategg.htm` — Main web interface, games, audio settings, and Dev Tools dashboard.
* `overlay.html` — Transparent OBS alert overlay served at `/overlay`.
* `tray-server.ps1` — PowerShell HTTP server (`Port 8080`), Discord WebSocket bot, and Windows system tray controller.
* `Start lathgate.bat` — Launcher script to start the tray server cleanly.
* `token.txt` — Local file storing your Discord bot token (ignored by Git).

## Setup & Installation

### 1. Discord Bot Token
1. Enable **Message Content Intent** under **Privileged Gateway Intents** in the [Discord Developer Portal](https://discord.com).
2. Create a plain text file named `token.txt` in the project folder and paste your bot token inside (or run the server once to auto-generate `token.txt`).

### 2. Windows Port 8080 & Firewall Setup (Run Once as Admin)
Open **Command Prompt as Administrator** and run:
```cmd
netsh http add urlacl url=http://+:8080/ user=Everyone
netsh advfirewall firewall add rule name="Lathgate Port 8080" dir=in action=allow protocol=TCP localport=8080 profile=any
```

### 3. Launch & Connect
1. Double-click **`Start lathgate.bat`** to launch the server in your Windows System Tray.
2. **Host PC:** Open `http://lathgate.local:8080` or `http://localhost:8080`.
3. **Mobile / LAN Devices:** Open your PC's LAN IP URL shown in the tray menu (e.g., `http://192.168.1.x:8080/`).
4. **OBS Browser Source:** Set the URL to `http://localhost:8080/overlay` (or `http://lathgate.local`).

## Recommended `.gitignore`
Keep your bot token and local runtime data out of Git commits:
```text
token.txt
alerts.json
access.json
clip.json
guestbook.json
scores.json
ttt.json
server-error.log
shared/
```
