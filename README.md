# TinyMonitor

A lightweight, native macOS menu bar utility written in Swift that displays real-time CPU
usage (`%`), memory usage (`GB`), and color-coded sparkline graphs directly in the top
bar-with zero third-party dependencies.

## Features
- **Live Top Bar Graphs:** Rolling sparklines for CPU and RAM usage updated every 1.5 seconds.
- **Color-Coded Thresholds:** Automatically shifts from green (`< 60%`) to orange (`60%-84%`) to red (`≥ 85%`).
- **Low Footprint:** Uses macOS Mach kernel APIs (`host_processor_info` and `host_statistics64`) with `< 0.1%` CPU overhead and no Dock icon.
- **Adaptive Theme:** Matches macOS Light and Dark mode automatically.

---

## Requirements
- macOS (Apple Silicon or Intel)
- Xcode Command Line Tools (`xcode-select --install`)
