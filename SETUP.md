# AP SpeedDash — setting up another computer

The ESP32 keeps its firmware and settings (HUDs, colors, shift light, video standard) in
its own flash. **Using** the dashboard needs no computer. A computer is only needed to
change the firmware, rebuild the app or (re)install the app on an iPhone.

## Repository layout

| Path | What |
|---|---|
| `lib/`, `android/`, `ios/`, `test/` | Flutter app (Android: Bluetooth Classic, iPhone: BLE) |
| `firmware/ESP32_BT_Bridge/` | ESP32 firmware (Arduino) |
| `firmware/patches/Panel_CVBS.inl` | LovyanGFX 1.3.0 patch needed by ESP32 core 4.x |
| `firmware/setup-windows.ps1` | One-shot firmware toolchain setup + compile (+ flash) |
| `.github/workflows/ios.yml` | Builds the unsigned iPhone `.ipa` on a macOS runner |

## Firmware (Windows)

```powershell
gh repo clone MatheusVitalinosearoM/ap-speeddash
cd ap-speeddash
powershell -ExecutionPolicy Bypass -File firmware\setup-windows.ps1 -Port COM3
```

Pinned versions: ESP32 core `esp32:esp32@4.0.0`, `LovyanGFX@1.3.0` (+ patch), `mcp_can@1.5.1`,
board "ESP32 Dev Module", partition "Huge APP (3MB No OTA)".
USB driver for the DevKitC V4: Silicon Labs "CP210x Universal Windows Driver".

## Android app

Download the APK or build it: Flutter 3.41.4, then `flutter build apk --release`
(output `build/app/outputs/flutter-apk/app-release.apk`, universal APK).

## iPhone app

1. GitHub → Actions → **iOS IPA** → Run workflow → download the artifact `.ipa`.
2. Install with [xtool](https://github.com/xtool-org/xtool) on WSL (Ubuntu): `xtool auth login`,
   then `xtool install AP-SpeedDash-x.y.z-unsigned.ipa` with the iPhone on USB (usbipd).
   With a free Apple ID the app runs for 7 days; reinstall over it to renew (data is kept).
