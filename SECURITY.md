# Security Policy

## Supported Versions

| Version | Supported |
| ------- | --------- |
| 1.0.x   | Yes       |

## Privacy & Audio Processing Guarantee

Decibel runs 100% locally on your Mac using macOS 14.2+ CoreAudio Process Taps (`CATapDescription` + `AudioHardwareCreateProcessTap`).

- **No network access:** Decibel makes zero outbound network requests and contains no analytics, telemetry, or third-party SDKs.
- **No audio recording:** Audio buffers are gain-scaled and metered strictly in memory on the real-time audio thread and are never written to disk or transmitted.
- **No kernel extensions or virtual drivers:** Audio interception stops automatically whenever Decibel quits.

## Reporting a Vulnerability

If you discover a security issue or vulnerability in Decibel, please report it privately using **GitHub Security Advisories** on the repository:

1. Go to the **Security** tab of `srikarsatyawada/Decibel`.
2. Click **Report a vulnerability** to open a private advisory.

Please avoid posting unpatched security vulnerabilities in public GitHub issues. We aim to acknowledge reports within 72 hours.
