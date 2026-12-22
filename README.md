<div align="center">

<img src="docs/images/hero.png" alt="LAN Scanner: who is on my network?" width="100%">

# LAN Scanner

**Who is on my network?** Find every device on your Wi-Fi, give them names, and get an alert when a stranger joins.

[![Flutter](https://img.shields.io/badge/Flutter-%E2%89%A5%203.47-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-%E2%89%A5%203.14-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![Platform](https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=white)](#-run-the-app-frontend)
[![SQLite](https://img.shields.io/badge/Storage-SQLite-003B57?logo=sqlite&logoColor=white)](#-data-model)
[![Privacy](https://img.shields.io/badge/Cloud-none-4A3FCB)](#-privacy)

[Features](#-features) ·
[Screenshots](#-screenshots) ·
[Architecture](#-architecture) ·
[Install the APK](#-download-the-apk) ·
[Run the frontend](#-run-the-app-frontend) ·
[Run the backend](#-run-the-engine-backend)

</div>

---

## Why this app?

Your router's admin page is ugly, slow, and shows cryptic names. **LAN Scanner** is a small Android app that answers one question: *who is connected to my Wi-Fi right now, and did someone new just show up?*

- **No account, no server, no cloud.** Every scan, name and history entry stays in a SQLite file on the phone.
- **Human names, not IP addresses.** `Living Room TV` instead of `192.168.1.10`.
- **A notification the moment an unknown device joins.**

---

## Features

| | Feature | How it works |
|---|---|---|
| **Scan** | Full subnet sweep | Reads the phone's Wi-Fi address, computes the subnet, then probes every host in parallel (ICMP ping + TCP connects on 9 common ports) |
| **Naming** | Friendly device names | A "naming ladder": your own label → mDNS → SSDP/UPnP → reverse DNS → NetBIOS (Windows PCs) → hardware vendor (MAC prefix lookup over a 40 000-entry OUI table) → IP. The router and this phone are labelled |
| **Alerts** | New-device notifications | Any untrusted device that joins triggers a local notification. Tap **"It's mine"** to stop alerts for that device |
| **Monitoring** | Automatic scans | Optional switch in Settings (off by default): one scan now, then one every 5 minutes while the app is open |
| **History** | Timeline of changes | New device, joined, left, IP changed, renamed, scan finished, all stored and browsable |
| **Smart presence** | No false "left" events | A device must miss **2 scans in a row** before it is marked offline (phones and IoT radios sleep) |
| **Baseline** | No alert storm on day one | The first scan marks the existing network as trusted, so only *later* arrivals are flagged |
| **Manage** | Rename, trust, delete | Per-device detail page with MAC, vendor, hostname, first/last seen |
| **Settings** | Scan on launch, automatic monitoring, alerts on/off | Plus one-tap history wipe that keeps your device names |
| **Privacy** | Zero network egress | The app never talks to the internet. Location permission is requested only because Android requires it to read the Wi-Fi name |

---

## Screenshots

<div align="center">

| Onboarding | Scanning | Devices |
|:---:|:---:|:---:|
| <img src="docs/screenshots/onboarding.png" width="230"> | <img src="docs/screenshots/scanning.png" width="230"> | <img src="docs/screenshots/devices.png" width="230"> |
| *Plain-language intro: what is read and why* | *Live progress while the subnet is swept* | *Network summary and device list* |

| Device detail | Rename | Scan |
|:---:|:---:|:---:|
| <img src="docs/screenshots/device-detail.png" width="230"> | <img src="docs/screenshots/rename.png" width="230"> | <img src="docs/screenshots/scan.png" width="230"> |
| *MAC, vendor, hostname, trust status* | *Validated name (1 to 30 characters)* | *Progress ring and latest changes* |

| History | Settings | Devices (after rename) |
|:---:|:---:|:---:|
| <img src="docs/screenshots/history.png" width="230"> | <img src="docs/screenshots/settings.png" width="230"> | <img src="docs/screenshots/devices-renamed.png" width="230"> |
| *Every join, leave, rename and scan* | *Alerts, scan-on-start, privacy* | *Custom name now wins over the hostname* |

</div>

> **About these screenshots.** A browser cannot open raw sockets or SQLite, so the app's web build runs against a built-in **demo network** (4 fake devices, SSID *Dar_WiFi 5G (demo)*). The screens are the real Flutter UI; on a phone the same screens show your actual Wi-Fi.

---

## Architecture

The app follows **MVC with a separate scan engine and data layer**. Views never touch sockets or SQL; everything flows through one `ScanController`.

```mermaid
flowchart TB
    UI["<b>View</b> · lib/views, lib/widgets<br/>Onboarding · Devices · Scan · History · Settings · Device detail"]
    CTRL["<b>Controller</b> · ScanController (ChangeNotifier)<br/>scan orchestration, merge rules, trust, rename"]
    MODEL["<b>Model</b> · Device, DeviceEvent"]

    subgraph ENGINE["Scan engine · lib/engine"]
        SCAN[NetworkScanner]
        PROBE["Prober<br/>ping + TCP"]
        NAME["NamingLadder<br/>mDNS, SSDP, rDNS, NetBIOS"]
        SUB[SubnetCalculator]
        DIFF[DiffEngine]
        SCAN --> PROBE
        SCAN --> NAME
        SCAN --> SUB
    end

    subgraph DATA["Data · lib/data"]
        REPO[DeviceRepository]
        OUI[OuiLookupService]
    end

    NOTIF[NotificationService]
    NATIVE["AndroidNet → MainActivity.kt<br/>Wi-Fi info, multicast lock, permissions"]
    DB[("SQLite<br/>lan_scanner.db")]
    CSV[/"assets/oui.csv"/]
    LAN(("Local<br/>Wi-Fi"))

    UI -- "user actions" --> CTRL
    CTRL -- "notifyListeners()" --> UI
    CTRL --- MODEL
    CTRL --> SCAN
    CTRL --> DIFF
    CTRL --> REPO
    CTRL --> NOTIF
    SCAN --> NATIVE
    NAME --> OUI
    OUI --> CSV
    REPO --> DB
    PROBE -.-> LAN
    NAME -.-> LAN

    classDef v fill:#ECE9FF,stroke:#4A3FCB,color:#1b1464
    classDef c fill:#4A3FCB,stroke:#2a2290,color:#fff
    classDef e fill:#FFF3DC,stroke:#E8A33D,color:#5a3b00
    classDef d fill:#E6F4EA,stroke:#2e7d32,color:#12391a
    class UI v
    class CTRL c
    class SCAN,PROBE,NAME,SUB,DIFF,NATIVE e
    class REPO,OUI,DB,CSV,MODEL,NOTIF d
```

### What happens during a scan

```mermaid
sequenceDiagram
    autonumber
    actor U as User
    participant V as View
    participant C as ScanController
    participant S as NetworkScanner
    participant P as Prober
    participant N as NamingLadder
    participant R as DeviceRepository
    participant L as Notifications

    U->>V: Tap "Scan"
    V->>C: runScan()
    C->>S: scan(onProgress)
    S->>S: Wi-Fi IP + prefix → SubnetCalculator (e.g. 192.168.1.0/24)
    S->>P: sweep(254 hosts, 50 in parallel)
    loop every host
        P->>P: ping + TCP on 9 ports, first answer wins
        P-->>V: progress done / total
    end
    P-->>S: addresses that answered
    S->>P: readArpTable() (MACs, when Android allows it)
    S->>N: hostnames(alive) + vendorFor(mac)
    N-->>S: names (mDNS → SSDP → reverse DNS → NetBIOS)
    S-->>C: ScanResult(cidr, ssid, hosts)
    C->>C: merge into known devices, apply the 2-missed-scans rule
    C->>C: DiffEngine → new / joined / left / IP changed
    C->>R: saveScan(), one transaction
    alt untrusted device appeared
        C->>L: notifyNewDevices()
    end
    C-->>V: notifyListeners() → UI redraws
```

### The naming ladder

Every device gets the best name we can find. The first rung that answers wins.

```mermaid
flowchart LR
    A([Device found]) --> B{You gave it<br/>a name?}
    B -- yes --> Z([Display name])
    B -- no --> C{mDNS<br/>.local name?}
    C -- yes --> Z
    C -- no --> D{SSDP / UPnP<br/>friendlyName?}
    D -- yes --> Z
    D -- no --> E{Reverse DNS<br/>DHCP hostname?}
    E -- yes --> Z
    E -- no --> H{NetBIOS<br/>Windows name?}
    H -- yes --> Z
    H -- no --> F{MAC prefix in<br/>the OUI table?}
    F -- yes --> Z
    F -- no --> G[Fallback: IP address] --> Z

    style Z fill:#4A3FCB,color:#fff,stroke:#2a2290
    style A fill:#ECE9FF,stroke:#4A3FCB
```

### Device lifecycle

```mermaid
stateDiagram-v2
    direction LR
    [*] --> Online: first scan ever (trusted baseline)
    [*] --> New: seen on a later scan
    New --> Online: opened, or "It's mine"
    Online --> Offline: missed 2 scans in a row
    Offline --> Online: answers again (joined)
```

A device that misses a **single** scan stays online: phones and smart-home radios sleep, and a false "left" alert would be noise.

### Data model

Everything the app remembers lives in one SQLite file (`lan_scanner.db`).

```mermaid
erDiagram
    DEVICES ||--o{ SIGHTINGS : "seen in"
    SCANS   ||--o{ SIGHTINGS : "contains"
    DEVICES ||--o{ EVENTS    : "has history"

    DEVICES {
        text id PK "mac:… or host:… or ip:…"
        text ip
        text mac
        text hostname
        text vendor
        text label "name typed by the user"
        int first_seen
        int last_seen
        int is_online
        int is_new
        int trusted
    }
    SCANS {
        int id PK
        int at
        text cidr
        int found
    }
    SIGHTINGS {
        int scan_id FK
        text device_id FK
        text ip
    }
    EVENTS {
        int id PK
        text type "newDevice, joined, left, ipChanged, renamed, scan"
        int at
        text device_id
        text detail
    }
    SETTINGS {
        text key PK
        text value
    }
```

---

## Download the APK

A ready-to-install Android build is attached to the **[Releases page](../../releases/latest)**.

1. Download `app-release.apk` (or `app-debug.apk`) on your phone.
2. Open it and allow *"Install unknown apps"* for your browser or file manager when asked.
3. Launch **LAN Scanner**, tap **Start my first scan**, and accept the Location and Notification prompts. Location is only used by Android to reveal the Wi-Fi name.

Or install from a computer with USB debugging on:

```bash
adb install -r app-release.apk
```

> The phone must be connected to the **Wi-Fi** network you want to scan.

---

## Run the app (frontend)

The frontend is the Flutter app: screens in `lib/views`, state in `lib/controllers`.

### Prerequisites

| Tool | Version |
|---|---|
| Flutter SDK (stable) | **≥ 3.47** (Dart **≥ 3.14**, see `pubspec.lock`) |
| Android SDK | platform **API 37** + build tools (`compileSdk = 37`) |
| JDK | 17 or newer (bundled with Android Studio) |
| Device | Android phone with USB debugging, or an emulator on a Wi-Fi-like network |

Check your setup with `flutter doctor`.

### Steps

```bash
# 1. Get the code
git clone https://github.com/Skan22/lan-scanner.git
cd lan-scanner

# 2. Install Dart/Flutter dependencies
flutter pub get

# 3. Plug in an Android phone (USB debugging on) and run
flutter devices
flutter run
```

### Build the APK yourself

```bash
flutter build apk --release
# → build/app/outputs/flutter-apk/app-release.apk
```

### Try it without a phone (demo mode)

The browser cannot open raw sockets, so the web build uses a simulated network of four devices. It is handy to explore the UI:

```bash
flutter run -d chrome
```

---

## Run the engine (backend)

**There is no remote server.** By design, the "backend" of LAN Scanner is the code that runs *on the phone*, below the UI:

| Backend part | Location | Responsibility |
|---|---|---|
| Scan engine | `lib/engine/` | Subnet maths, host probing, ARP table, naming ladder, scan diffing |
| Data layer | `lib/data/` | SQLite repository (`sqflite`), OUI vendor lookup |
| Native bridge | `android/.../MainActivity.kt` | Wi-Fi address, multicast lock, runtime permissions |
| Notifications | `lib/services/` | Local "new device" alerts |

Because nothing is deployed, there is no API to start and no database server to install: **SQLite is embedded and created automatically on first launch**. The setup is the same Flutter toolchain as above.

### Run and verify the backend

The engine and data layer are covered by unit tests that run on your computer (no phone needed). The repository tests use `sqflite_common_ffi`, so they need the SQLite shared library (`libsqlite3`) installed on Linux.

```bash
flutter pub get

flutter test                              # everything
flutter test test/subnet_test.dart        # subnet calculator
flutter test test/prober_test.dart        # host probing
flutter test test/naming_ladder_test.dart # naming ladder (mDNS / SSDP / rDNS / OUI)
flutter test test/diff_test.dart          # join / leave / IP-change detection
flutter test test/device_repository_test.dart  # SQLite persistence
flutter test test/scan_controller_test.dart    # end-to-end controller logic
flutter analyze                           # static analysis
```

| Test file | What it checks |
|---|---|
| `subnet_test.dart` | CIDR parsing, netmask conversion, host ranges (/16, /23, /24, /30, /31, /32), invalid input |
| `prober_test.dart` | Concurrency cap, results in sweep order with progress, "ping or any port answers = alive", refused TCP = a machine is there |
| `naming_ladder_test.dart` | Vendor from MAC prefix, random private MACs, hostname cleanup, SSDP `LOCATION` and UPnP `friendlyName` parsing, NetBIOS answers, router and phone labels |
| `diff_test.dart` | Baseline scan creates no events; new / joined / left / IP-changed detection |
| `device_test.dart` | Name priority, identity key, private-MAC detection, database round-trip, "time ago" |
| `device_repository_test.dart` | Save and reload a scan, atomic rename, no half-written scans, history wipe keeps devices, trust and settings persistence |
| `scan_controller_test.dart` | Baseline, new-device alerts, the 2-missed-scans rule, rename limits, trust, duplicate-device handling, alerts off |
| `widget_test.dart` | Onboarding then scan fills the list; device detail and rename; automatic monitoring |
| `live_scan_test.dart` | *Opt-in:* real sweep of your own LAN (`LIVE=1 flutter test test/live_scan_test.dart`), skipped by default |

---

## Permissions

| Permission | Why |
|---|---|
| `INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE` | Open sockets to local hosts and read the Wi-Fi state (no traffic leaves your LAN) |
| `CHANGE_WIFI_MULTICAST_STATE` | Hold a multicast lock during name discovery (mDNS / SSDP) |
| `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION` | Android only reveals the Wi-Fi name (SSID) with Location. Your position is never read or stored |
| `POST_NOTIFICATIONS` | "New device on your network" alerts |
| `ACCESS_LOCAL_NETWORK` | Required on recent Android versions to reach other devices on the LAN |

## Privacy

- No account, analytics, ads, or crash reporting.
- No data is ever sent off the phone. The only traffic is to your own LAN.
- *Settings → Delete history* wipes scans and events; deleting a device removes it and its history.

## Known limits

- **MAC addresses are hidden on Android 10+.** The app then falls back to hostname or IP as the device identity, and the vendor can't be looked up. The detail page says *"Hidden by Android"*.
- **Random "private" MACs** (iOS, recent Android) carry no vendor information by design. The app labels them as such.
- Alerts come only from scans made **while the app is open**; scanning with the app closed is planned.
- Networks larger than a `/22` are limited to your own `/24` to keep a scan around 20 seconds.
- Wi-Fi networks with **client isolation** hide other devices from the phone.
- Android only. There is no iOS target.

## Project structure

```text
lan-scanner/
├── lib/
│   ├── main.dart                 # entry point, theme, wiring
│   ├── controllers/              # ScanController (state + orchestration)
│   ├── engine/                   # scanner, prober, naming ladder, subnet, diff
│   ├── data/                     # SQLite repository, OUI vendor lookup
│   ├── models/                   # Device, DeviceEvent
│   ├── services/                 # local notifications
│   ├── views/                    # onboarding, devices, scan, history, settings, detail
│   └── widgets/                  # DeviceCard, StatusChip
├── android/                      # Android host app + MainActivity.kt bridge
├── assets/oui.csv                # MAC prefix → vendor table (~40 000 rows)
├── test/                         # unit and widget tests
├── docs/                         # screenshots and banner used by this README
└── rapport/                      # project progress report
```

## Tech stack

Flutter · Dart · Material 3 · `sqflite` · `network_info_plus` · `multicast_dns` · `flutter_local_notifications` · Kotlin (platform channel)
