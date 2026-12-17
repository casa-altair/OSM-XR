# OSM-XR — technical documentation

## Architecture overview

```mermaid
flowchart LR
  subgraph iPhone["OSM-XR (iPhone)"]
    ARV[ARView / RealityKit]
    Panels[UIKit panels homography]
    Hands[Vision hand pose]
    CastC[Cast client]
    Stereo[Stereo / glasses pipeline]
  end
  subgraph Mac["OSM-XR Cast (Mac)"]
    Cap[ScreenCaptureKit]
    Enc[H.264 VideoToolbox]
    Srv[TCP + Bonjour server]
    Inj[CGEvent input injection]
  end
  ARV --> Panels
  Hands --> Panels
  CastC <-->|LAN| Srv
  Cap --> Enc --> Srv
  CastC --> Panels
  Inj <-- Srv
```

### iOS layers

| Area | Path | Notes |
|------|------|--------|
| Shell | `App/OmniXRApp.swift` | SwiftUI host; orientation policy for glasses |
| Scene | `Spatial/SpatialViewController.swift` | Modes, panels, recenter, cast integration |
| Panels | `Panels/*` | Browser, cast, settings, widgets, help |
| Hands | `Hands/*` | `VNDetectHumanHandPoseRequest` on AR frames |
| Stereo | `Spatial/StereoView.swift` | `CAReplicatorLayer` + Metal mirror for right eye |
| Cast | `Cast/CastClient.swift`, `CastMedia.swift` | Network.framework client, decode + gestures |
| Settings | `App/AppSettings.swift` | UserDefaults + `NotificationCenter` |

### macOS cast pipeline

1. **ScreenCapturer** — `SCStream` video + audio from display or window  
2. **H264Encoder** — Hardware encoder, low-latency settings  
3. **CastServer** — Single client; framed messages (see below)  
4. **InputInjector** — Maps normalized phone coordinates to Mac screen; requires Accessibility trust  
5. **PairingStore** — 6-digit PIN + hashed device tokens (persistent pairing)

### Shared

- `shared/CastProtocol.swift` — Message types, `RemoteInput`, parsing helpers  
- `shared/Brand.swift` — `OSM-XR` / `OSM-XR Cast` display strings  

---

## AR panel rendering

Each floating screen is a `PanelChromeView` (UIKit) parented in a `PassthroughView`. Every frame:

1. `SpatialPanel.corners()` returns world-space quad corners.  
2. `ARCamera.projectPoint` or `ARView.project` maps corners to screen.  
3. `Homography.transform` sets `layer.transform` so the view paints on the quad.  

Nearest panel is last in subview order so hit-testing prefers the front window.

---

## Modes

### AR (`AppSettings.mode == .ar`)

- `ARWorldTrackingConfiguration` with optional person segmentation  
- Hands on by default (toggle in settings / HUD)  
- Panels placed upright on a horizontal forward arc  

### VR (`mode == .vr`)

- Environment from `VREnvironment` (procedural rooms / 360° image)  
- **Walk** — AR session with black background (hidden camera, 6DoF)  
- **Head only** — `HeadTracker` + `PerspectiveCamera`, camera off  

### VR glasses (`settings.glasses`)

- Landscape lock, side-by-side layout  
- `TouchCatcherView` — screen press = centre reticle click  
- `GlassesDock` — menu below gaze; locks position when expanded  
- Right-eye 3D copy via `ARView.renderCallbacks.postProcess` on device (not simulator)  

### VR recenter (two-step)

1. Tap **Recenter** → banner: aim with your head.  
2. Touch screen or headset button → `applyRecenter()` places panels on a plane perpendicular to **current** gaze (`setPoseFacingViewer`).  

---

## Hand interaction

| Gesture | Behavior |
|---------|----------|
| Point + dwell ~2 s | Click control (1 s wait + 1 s ring fill) |
| Pinch | Click / drag target under cursor |
| Pinch + move on web | Scroll |
| Pinch on cast video | Mac pointer drag; dwell for click |
| Open palm (still) | Radial launcher |
| Fist | Close launcher |

Joint mapping uses `ARFrame.displayTransform` and Vision orientation per interface orientation.

---

## Mac cast protocol

**Service:** Bonjour `_omnixr-cast._tcp`  
**Framing:** `[UInt32 BE length][UInt8 type][payload]`  

| Type | Value | Payload |
|------|-------|---------|
| hello | 1 | JSON `HelloPayload` (PIN or saved token) |
| accepted | 2 | JSON `AcceptedPayload` |
| rejected | 3 | reason string |
| videoConfig | 10 | SPS/PPS or format description |
| videoFrame | 11 | flags byte + H.264 NAL |
| audio | 20 | Int16 PCM interleaved |
| requestKeyframe | 30 | empty |
| input | 40 | JSON `RemoteInput` |

**RemoteInput** cases: `move`, `down`, `drag`, `up`, `click`, `scroll`, `text`, `key`.

Pairing: Mac shows 6-digit PIN; phone sends `hello` with PIN once; Mac returns long-lived `token` stored hashed on Mac and in `PhonePairingStore` on phone.

---

## Browser panel

- Main **Browser** uses desktop Safari user-agent + `WKWebpagePreferences.preferredContentMode = .desktop`.  
- **Desktop / Mobile** toggle reloads with the chosen mode.  
- YouTube / Spotify panels stay on mobile URLs for embed/PiP behavior.  

---

## Permissions

### iOS

| Key | Reason |
|-----|--------|
| Camera | AR + hand tracking |
| Local network | Bonjour discovery |
| Location (when in use) | Open-Meteo weather widget |
| Background audio | Cast audio continuation |

### macOS

| Permission | Reason |
|------------|--------|
| Screen Recording | Capture display/window |
| Accessibility | Inject mouse/keyboard |
| Local network | Bonjour listener |

---

## Build & project generation

`project.yml` defines targets **OmniXR** (product name **OSM-XR**) and **OmniXRCast** (**OSM-XR Cast**). After editing:

```bash
xcodegen generate
```

**Signing:** Copy `Config/Signing.xcconfig.example` → `Config/Signing.xcconfig` and set `DEVELOPMENT_TEAM`. That file is gitignored. Do not commit certificates, `.p8` keys, or provisioning profiles.

**CLI install (example):**

```bash
xcodebuild -project OmniXR.xcodeproj -scheme OmniXR \
  -destination 'id=YOUR_DEVICE_UDID' -allowProvisioningUpdates \
  -derivedDataPath build/dd build
xcrun devicectl device install app --device YOUR_UDID \
  build/dd/Build/Products/Debug-iphoneos/OSM-XR.app
```

---

## Tools

| Path | Purpose |
|------|---------|
| `tools/make_icons.swift` | Renders App Icon sets for iOS and macOS |
| `tools/spike/` | Simulator test for `CAReplicatorLayer` / stereo |

---

## Known limitations

- **Mono S2S** — Both eyes see the same 2D image; not true stereoscopic 3D per panel.  
- **WKWebView in stereo** — Replicated on simulator; on device, UIKit replicates, Metal scene is mirrored in post-process.  
- **Other iOS apps** — Cannot embed Netflix/Teams native UI; use web, deep links + PiP, or Mac cast.  
- **Free developer account** — App expires after ~7 days; reinstall from Xcode.  
- **Single cast client** — One iPhone per Mac cast session.  

---

## Demos folder

`demos/` contains the original browser-based AR experiments used as design reference. They are not part of the Xcode build.

---

## File map (iOS, condensed)

```
ios/OmniXR/
├── App/           OmniXRApp, AppSettings
├── Spatial/       AR/VR scene, stereo, dock, environments, panels pose
├── Panels/        Browser, Cast, Settings, Widgets, Help
├── Hands/         Tracker, overlay, interaction
├── Cast/          Client, video/audio views
└── UI/            Theme, launcher
```

## File map (macOS)

```
mac/OmniXRCast/
├── CastController.swift   Orchestration, UI state
├── CastServer.swift       Network listener
├── ScreenCapturer.swift   SCK capture
├── H264Encoder.swift      VT compression
├── InputInjector.swift    Remote control
├── PairingStore.swift     PIN + tokens
└── OmniXRCastApp.swift    SwiftUI UI
```

---

## Future directions (not implemented)

- Encrypted cast stream  
- Saved panel layouts  
- Virtual keyboard in AR  
- visionOS target  
- Official SDK integrations (only web/deep link + Mac desktop today)