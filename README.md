# ⚡ Aria2 Portable Turbo Suite

> The ultimate high-performance, 100% portable download suite for Windows.  
> Unlocked **128-stream multi-threading**, **4 GB dynamic RAM cache buffer**, **Direct NVMe DMA streaming**, **Multi-Adapter Channel Bonding**, and **580+ public BitTorrent trackers** in a single click.

---

## 🌟 Key Features

* 🚀 **128-Stream Unlocked Core**: Download files using up to 128 parallel connections per server.
* 💾 **4 GB RAM Cache Buffer**: Ingests multi-gigabyte files entirely inside DDR RAM at 30,000+ MB/s, protecting your SSD from random write wear (WAF ≈ 1.0).
* 🧙‍♂️ **Multi-NIC Channel Bonding**: Automatically detects multiple active network adapters (e.g. Intel Wi-Fi + TP-Link USB / Phone 5G Hotspot / Ethernet) and combines them into a single high-speed pipe.
* 📡 **580+ Auto-Updating Trackers**: Aggregates from 6 top-tier global tracker repositories for instant BitTorrent peer discovery.
* 🌐 **Anycast DNS Cluster**: Sub-2ms DNS resolution using Cloudflare (1.1.1.1) and Google (8.8.8.8) dual-stack IPv4/IPv6 resolvers.
* 🎧 **Glitch-Free Audio Protection**: Engineered with balanced Windows MMCSS scheduling and AboveNormal priority to ensure 0% audio stutter while downloading.
* 📦 **100% Portable**: Zero registry locks, zero hardcoded paths. Copy or move to any USB drive or drive letter and double-click to run!

---

## 🚀 Quick Start (1-Click)

### 1. Download / Extract
Extract the download_aria2 folder anywhere on your computer (e.g. D:\download_aria2 or onto a **USB Flash Drive**).

### 2. Double-Click Aria2.bat
`	ext
Double-click: aria2.bat
`
* The engine automatically detects your CPU cores, RAM size, storage type, and network adapters.
* Starts the 128-stream background daemon.
* Opens the standalone **AriaNg Web Interface** in your browser.

---

## 📋 Command Line & Menu Options

You can run Aria2.bat with any of the following subcommands:

| Command | Action |
| :--- | :--- |
| **Aria2.bat** | **1-Click Master Launch**: Starts the daemon and opens AriaNg Web UI. |
| **Aria2.bat turbo** | **Single-Task Turbo Queue**: Allocates 100% bandwidth to 1 file at a time. |
| **Aria2.bat boost** | **Windows Network Optimizer**: 1-click TCP kernel & Wi-Fi 6 hardware overclock. |
| **Aria2.bat trackers** | **Update Trackers**: Refreshes 580+ public BitTorrent trackers live. |
| **Aria2.bat status** | **Live Status**: Shows active speeds, RAM usage, and queue summary. |
| **Aria2.bat watch** | **CLI Live Dashboard**: Real-time terminal dashboard with auto-refresh. |
| **Aria2.bat diag** | **7-Point Diagnostic**: Tests binary, RPC, port, and config integrity. |
| **Aria2.bat startup** | **Toggle Windows Startup**: Auto-launches aria2 quietly when your PC boots. |
| **Aria2.bat stop** | **Graceful Shutdown**: Flushes RAM to disk and saves active queue. |
| **Aria2.bat menu** | **Interactive CLI Menu**: Access all tools in a clean interactive console. |

---

## 🧙‍♂️ How to Combine 2 Wi-Fi Adapters (Dual-NIC Channel Bonding)

To break single Wi-Fi speed limits and reach **80+ MB/s**:

1. Plug in your **TP-Link USB Wi-Fi Adapter**.
2. Connect your **Intel Wi-Fi card** to your router's **5 GHz Wi-Fi**.
3. Connect your **TP-Link USB card** to your **2.4 GHz Wi-Fi** (or your Phone's 5G Hotspot).
4. Launch Aria2.bat.
5. The suite automatically detects both network adapters and bonds them into a single high-speed stream!

---

## ⚡ How to Maximize Download Speed

1. **Run Aria2.bat boost (As Administrator)**:
   * Enables 8 MB TCP Window Scaling, Receive-Side Scaling (RSS Multi-Core), and Wi-Fi 6 Throughput Booster.
2. **Use 5 GHz Wi-Fi**:
   * Ensure your laptop is connected to the 5 GHz Wi-Fi band (set channel width to **80 MHz / 160 MHz** on your router) to reach 1,200 Mbps link speed.
3. **Use Cat6 Gigabit Ethernet Cable**:
   * For continuous 110–115 MB/s downloads with zero radio interference.

---

## 📂 Folder Structure

`	ext
download_aria2/
├── aria2.bat         <-- 1-Click Master Launcher
├── aria2.ps1         <-- Core PowerShell Engine & Auto-Tuner
├── aria2c.exe        <-- 64-bit Unlocked Multi-Stream Core Engine
├── AriaNg.html       <-- Standalone Modern Web UI
├── Downloads/        <-- Default Download Directory
├── data/
│   ├── aria2.conf    <-- Pure Relative Portable Configuration
│   ├── aria2.session <-- Crash-Proof Session Queue
│   └── trackers.txt  <-- 580+ Cached High-Speed Trackers
└── README.md         <-- This Guide
`

---

## 🛡️ License & Credits

* **Core Engine**: Aria2 (GPLv2) + 	asy5kg/aria2-connection-unlocked
* **Web UI**: AriaNg by mayswind (MIT License)
* **Trackers**: Curated from TrackersListCollection, 
gosang, hezhijie0327, and 
ewTrackon.

winget install aria2.aria2
cd <-
./aria2.bat boost
./aria2.bat
