# Lathgate.gg

A lightweight personal website, local network (LAN) hub, and Discord-integrated OBS stream alert server running on **Port 8080**.

## Overview
Lathgate.gg pairs a single-file web frontend (`lathgategg.htm`) with either a cross-platform Python 3 backend (`server.py`, designed for 24/7 hosting on a Raspberry Pi 4) or a zero-dependency PowerShell system tray backend (`tray-server.ps1`) for Windows. It hosts LAN utilities, casual multiplayer games, and a real-time Discord chat listener for OBS browser source alerts.

## Features
* **Frontend & Themes (`lathgategg.htm`):** Single-file web app with custom SVG icons, 6 built-in themes, custom color overrides, and per-device `localStorage` persistence.
* **LAN Hub & Games:** Shared LAN Guestbook, LAN Clipboard, LAN File Share (up to 50 MB), 8-bit Snake (with mute toggle), Reaction Timer, and 2-player LAN Tic-Tac-Toe, with 3-way synced usernames across Guestbook, Games, and Stream Alerts.
* **Stream Alerts (`overlay.html`):** Transparent OBS browser source triggered by `!hydrate` and `!stretch` in Discord or manually from Dev Tools and the system tray.
* **Discord Channel Lock & Persistent Cooldowns:** Restricts chat triggers to a specific Discord Channel ID (or listens across all channels when left blank) and saves settings to `alerts.json`.
* **Dev Tools Access Control:** Protects Dev Tools behind a 4-digit PIN and optional IP whitelist (`access.json`).

## File Structure
* `lathgategg.htm` — Main web interface and Dev Tools dashboard.
* `overlay.html` — Transparent OBS alert overlay served at `/overlay`.
* `server.py` — Cross-platform Python 3 HTTP server (`Port 8080`) and Discord WebSocket bot (recommended for Raspberry Pi).
* `tray-server.ps1` — Windows PowerShell HTTP server (`Port 8080`), Discord WebSocket bot, and system tray controller.
* `Start lathgate.bat` — Windows launcher script for `tray-server.ps1`.
* `token.txt` — Local file storing your Discord bot token (ignored by Git).

---

## Option A: Raspberry Pi 4 Setup (24/7 Background Service)

### 1. Clone Repo & Install Dependencies
```bash
cd ~
git clone https://github.com lathgate.gg
cd ~/lathgate.gg
sudo apt update && sudo apt install -y python3-websockets
```

### 2. Add Discord Bot Token & Remote Dev Access
1. Enable **Message Content Intent** under **Privileged Gateway Intents** in the [Discord Developer Portal](https://discord.com).
2. Save your bot token into `token.txt` and allow PIN-protected Dev Tools access from your LAN devices:
```bash
echo "YOUR_DISCORD_BOT_TOKEN" > ~/lathgate.gg/token.txt
echo '{"mode":"all","allowed":[]}' > ~/lathgate.gg/access.json
```

### 3. Enable Auto-Start on Boot (`systemd`)
Create `/etc/systemd/system/lathgate.service` (adjust `User` and paths if your Pi username differs):
```bash
sudo tee /etc/systemd/system/lathgate.service > /dev/null <<EOF
[Unit]
Description=Lathgate.gg LAN Hub & Stream Alerts
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$USER
WorkingDirectory=$HOME/lathgate.gg
ExecStart=/usr/bin/python3 $HOME/lathgate.gg/server.py
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now lathgate.service
```

### 4. Connect from Your Devices & OBS
* **Web Hub:** Open `http://raspberrypi.local:8080` (or `http://<pi-ip>:8080/`).
* **OBS Browser Source (on streaming PC):** Set the URL to `http://raspberrypi.local` (or `http://<pi-ip>:8080/overlay`).

---

## Option B: Windows PC Setup (System Tray Server)

### 1. Discord Bot Token
Create a plain text file named `token.txt` in the project folder and paste your Discord bot token inside.

### 2. Port 8080 & Firewall Reservation (Run Once as Admin)
Open **Command Prompt as Administrator** and run:
```cmd
netsh http add urlacl url=http://+:8080/ user=Everyone
netsh advfirewall firewall add rule name="Lathgate Port 8080" dir=in action=allow protocol=TCP localport=8080 profile=any
```

### 3. Launch & Connect
1. Double-click **`Start lathgate.bat`** to launch the server in your Windows System Tray.
2. **Host PC:** Open `http://lathgate.local:8080` or `http://localhost:8080`.
3. **OBS Browser Source:** Set the URL to `http://localhost:8080/overlay`.

---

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
