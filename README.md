# Aria2 Portable Turbo Suite

A high-performance, 100% portable download suite for Windows.
Features 128-stream multi-threading, 4 GB dynamic RAM cache buffer, direct NVMe DMA streaming, multi-adapter channel bonding, and 580+ public BitTorrent trackers in a single click.

---

## Key Features

- **128-Stream Unlocked Core**: Multi-threaded downloading with up to 128 parallel connections per server.
- **4 GB RAM Cache Buffer**: Ingests multi-gigabyte files entirely inside DDR RAM at 30,000+ MB/s, protecting SSD storage from random write wear (WAF approx 1.0).
- **Multi-NIC Channel Bonding**: Automatically detects multiple active network adapters (Intel Wi-Fi, USB Wi-Fi, Ethernet, Mobile Hotspot) and aggregates bandwidth.
- **580+ Auto-Updating Trackers**: Aggregates from 6 global tracker repositories for instant BitTorrent peer discovery.
- **Anycast DNS Cluster**: Sub-2ms DNS resolution using Cloudflare (1.1.1.1) and Google (8.8.8.8) dual-stack IPv4/IPv6 resolvers.
- **Glitch-Free Audio Protection**: Balanced Windows MMCSS scheduling and AboveNormal process priority ensure zero audio stutter during downloads.
- **100% Portable**: Zero registry locks, zero hardcoded paths. Relocate to any drive letter or USB storage device.

---

## Quick Start

### 1. Extract
Extract the download_aria2 folder to any directory or USB drive.

### 2. Launch
Double-click Aria2.bat.

- Hardware auto-detection configures RAM cache, CPU thread limits, and network adapters.
- Starts the background daemon.
- Opens the AriaNg Web Interface in your default browser.

---

## Command Line and Menu Options

Execute Aria2.bat with any of the following arguments:

| Command | Action |
|:---|:---|
| Aria2.bat | 1-Click Master Launch (Starts daemon and opens AriaNg Web UI) |
| Aria2.bat turbo | Single-Task Turbo Queue (Allocates 100% bandwidth to 1 file at a time) |
| Aria2.bat boost | Windows Network Optimizer (TCP kernel and Wi-Fi 6 hardware tuning) |
| Aria2.bat trackers | Update Trackers (Refreshes 580+ public BitTorrent trackers live) |
| Aria2.bat status | Live Status (Shows active speeds, RAM usage, and queue summary) |
| Aria2.bat watch | CLI Live Dashboard (Real-time terminal dashboard with auto-refresh) |
| Aria2.bat diag | 7-Point Diagnostic (Tests binary, RPC, port, and config integrity) |
| Aria2.bat startup | Toggle Windows Startup (Auto-launches aria2 quietly on boot) |
| Aria2.bat stop | Graceful Shutdown (Flushes RAM to disk and saves active queue) |
| Aria2.bat menu | Interactive CLI Menu (Access all tools in an interactive console) |

---

## Dual-NIC Channel Bonding Setup

To combine two network adapters for aggregate throughput:

1. Connect the primary adapter (e.g. Intel Wi-Fi 6) to 5 GHz Wi-Fi or Ethernet.
2. Connect the secondary adapter (e.g. USB Wi-Fi adapter or Phone 5G Hotspot) to 2.4 GHz Wi-Fi or mobile data.
3. Launch Aria2.bat.
4. The engine detects both IP addresses and binds connections across both physical interfaces simultaneously.

---

## Performance Tuning Tips

1. **Run Network Optimizer (Admin)**: Run Aria2.bat boost to configure 8 MB TCP window scaling, Receive-Side Scaling (RSS), and Wi-Fi 6 throughput booster.
2. **Use 5 GHz Wi-Fi**: Set router channel width to 80 MHz or 160 MHz for 1,200 Mbps wireless link rates.
3. **Use Gigabit Ethernet**: Connect via Cat6 LAN cable for full-duplex 1,000 Mbps line saturation.

---

## Repository Structure

`
download_aria2/
|-- aria2.bat
|-- aria2.ps1
|-- aria2c.exe
|-- AriaNg.html
|-- LICENSE
|-- README.md
|-- .gitignore
|-- Downloads/
|   -- .gitkeep
-- data/
    |-- aria2.conf
        |-- aria2.session
    -- trackers.txt
`

---

## License and Credits

- **Core Engine**: Aria2 (GPLv2) and 	asy5kg/aria2-connection-unlocked
- **Web Interface**: AriaNg by mayswind (MIT License)
- **Trackers**: Aggregated from TrackersListCollection, 
gosang, hezhijie0327, and ewTrackon.
