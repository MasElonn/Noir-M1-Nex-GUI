<div align="center">

<img src="Sources/NoirControlApp/Resources/noir-logo.png" alt="Noir Control logo" width="72" />

# Noir Control

**Native macOS configuration utility for the Noir M1-Nex mouse**

`macOS 14.0+` · `Swift 6.0` · `IOKit HID` · `SceneKit 3D`

</div>

> **Note — Unofficial Project:** Noir Control is a community effort built from protocol analysis. It has no affiliation with Noir Gear or Compx Inc, and you use it at your own risk.

<p align="center">
  <img src="docs/overview.png" alt="Noir Control overview" width="820" />
</p>

## Features

| Area | Capabilities |
| --- | --- |
| **3D Mouse View** | Interactive SceneKit model in `White` or `Black` finish with `3/4`, `Top`, `Front`, `Side`, `Logo`, and `Reset` camera controls. |
| **Button Assignments** | Click buttons directly on the 3D mouse or select any of 16 slots to map mouse actions, DPI actions, scroll directions, burst fire, media keys, shortcuts, or macros. |
| **DPI & Sensor** | Set polling rates from `125` Hz to `4000` Hz, up to 8 DPI stages (`200`–`10000` DPI), lift-off distance, motion sync, ripple control, angle snapping, and key debounce. |
| **Lighting & Power** | Switch DPI button LED between `Off`, `Static`, and `Breathing`, set brightness and speed, and set idle LED timeout and sensor sleep timers. |
| **Profiles & Macros** | Manage 16 keyboard shortcut slots, 16 macro slots, and 4 host-stored profiles that synchronize with onboard flash. |
| **Maintenance & Menu Bar** | Pair a 2.4 GHz receiver, back up or restore the `6,912`-byte flash image (`.bin`), inspect raw HID packets, and use quick menu bar controls. |

## Hardware & Requirements

| Item | Requirement |
| --- | --- |
| **OS** | macOS 14.0 (Sonoma) or later |
| **Toolchain** | Swift 6.0 or Xcode 16 or later |
| **Device** | Noir M1-Nex (`VID 0x3554`, wired `PID 0xF500`, 2.4 GHz `PID 0xF501`) |

## Quick Start

1. Open a terminal in `Noir-M1-Nex-GUI`:

```zsh
cd Noir-M1-Nex-GUI
```

2. Run the app directly via Swift Package Manager:

```zsh
swift run NoirControlApp
```

3. Or build a signed macOS app bundle at `dist/Noir Control.app`:

```zsh
./scripts/build-app.sh
```

4. Run the `NoirCoreTests` suite:

```zsh
swift test
```

## Input Monitoring Permission

Noir Control communicates with the mouse over IOKit HID.

1. Open **System Settings** → **Privacy & Security** → **Input Monitoring**.
2. Enable access for **Noir Control** (or your terminal app when using `swift run`).
3. Reconnect the mouse or 2.4 GHz receiver if the device does not appear immediately.

> **Caution:** Restoring a `.bin` flash backup or running a factory reset overwrites onboard mouse settings. Back up the current flash image first.

## Repository Layout

| Path | Description |
| --- | --- |
| `Package.swift` | Swift Package Manager manifest for `NoirCore`, `NoirControlApp`, and `NoirCoreTests` |
| `Sources/NoirCore` | IOKit HID transport, protocol constants, binary codecs, actor serialization, and `DeviceStore` |
| `Sources/NoirControlApp` | SwiftUI views, SceneKit GLB loader, 3D mouse view, and menu bar controller |
| `Tests/NoirCoreTests` | Unit tests for protocol constants, codecs, models, HID transport, and `DeviceStore` |
| `scripts/build-app.sh` | Release build and ad-hoc code signature script for `dist/Noir Control.app` |
