# OSM-XR

Spatial AR/VR for iPhone: floating screens, hand control, VR worlds, JioDive-style side-by-side mode, and optional **Mac screen casting** with remote mouse and keyboard.

Inspired by browser-based room AR demos; built as a native **Swift** app (ARKit, RealityKit, Vision, WebKit) plus a companion **macOS** caster.

## What you get

| Component | Platform | Role |
|-----------|----------|------|
| **OSM-XR** | iOS 18+ (iPhone, ARKit) | Main experience: AR camera, VR modes, panels, hands, headset UI |
| **OSM-XR Cast** | macOS 14+ | Streams Mac display + audio to the phone; accepts remote input |

## Requirements

- **Xcode** 16+ (tested with Xcode 27.x toolchains)
- **iPhone** with ARKit (no LiDAR required; hand tracking uses the rear camera)
- **Apple Developer** account for device install (free accounts: 7-day resign)
- **XcodeGen** to regenerate the Xcode project: `brew install xcodegen`
- **Mac + iPhone on the same Wi‑Fi** for casting

## Quick start

```bash
cd /path/to/AR-VR
cp Config/Signing.xcconfig.example Config/Signing.xcconfig
# Edit Config/Signing.xcconfig — set DEVELOPMENT_TEAM to your Apple Team ID
xcodegen generate
open OmniXR.xcodeproj
```

`Config/Signing.xcconfig` is **gitignored** so your Team ID never goes to GitHub. Only `Signing.xcconfig.example` is in the repo.

1. Select the **OSM-XR** scheme → your iPhone → Run.  
2. Trust the developer certificate on the device if prompted.  
3. For Mac cast: run the **OSM-XR Cast** scheme on your Mac, grant **Screen Recording** and **Accessibility** when asked, then on the phone: **Apps → Mac Cast**.

Regenerate icons (optional):

```bash
swift tools/make_icons.swift
```

## Features (summary)

- **AR mode** — Room camera, plane detection, floating UI panels warped into 3D space  
- **Hand gestures** — Point-and-dwell, pinch, scroll, palm launcher, two-hand resize  
- **VR mode** — Virtual environments (space, cinema, living room, 360° photo); camera off or hidden  
- **VR glasses** — Landscape side-by-side for phone-based headsets (e.g. JioDive); centre reticle + physical screen press  
- **Desktop browser** — Main browser panel requests desktop sites (Teams Web, WhatsApp Web, etc.)  
- **Mac Cast** — Low-latency H.264 over TCP; one-time PIN pairing; view-only or full control  
- **VR recenter** — Aim with your head, then touch the screen / headset button to align panels perpendicular to your gaze  

See **[DOCS.md](DOCS.md)** for architecture, permissions, pairing, and development notes.

## Repository layout

```
AR-VR/
├── project.yml           # XcodeGen spec (targets, signing, Info.plist keys)
├── OmniXR.xcodeproj/     # Generated — run xcodegen after editing project.yml
├── ios/OmniXR/           # iOS app sources
├── mac/OmniXRCast/       # macOS cast app sources
├── shared/               # Cast protocol + branding
├── tools/                # Icon generator, simulator spike
└── demos/                # Original web AR references (HTML)
```

## Bundle IDs (unchanged for upgrades)

- iOS: `com.omshree.omnixr`  
- macOS: `com.omshree.omnixr.cast`  

Display names: **OSM-XR** and **OSM-XR Cast**.

## License

No license file is included yet. Add one if you plan to publish or share the repo.

## Credits

- Web AR inspiration: demos under `demos/`  
- Built for personal / educational spatial computing on existing hardware (phone + optional Mac + cardboard-style headset)

## to dos
- add a keyboard for the input
- take voice input using Siri
