# Changelog

## Unreleased (v3.0.0)

- The public GHCR image includes the setup wizard, controller and terminal dashboard. The wizard saves `/config/.env` and can discover and select SMART disks and NVIDIA GPUs. The dashboard shows recent temperature and fan duty and includes a demo. [Quick Start](README.md#quick-start) · [PR #8](https://github.com/DF-wu/iDRACFanSpeedControl/pull/8)
- Sources include iDRAC, ESXi NVMe, Linux SMART, and local or remote NVIDIA GPUs. The controller rejects implausible raw readings, applies offsets, and uses the highest usable adjusted reading. With fail-safe enabled, each required source must supply a usable reading or the configured fail-safe duty is used. [Temperature sources](docs/TEMPERATURE_SOURCES.md)
- A failed IPMI fan write triggers a Dell automatic-control restore attempt. Normal container stop attempts restoration when `RESTORE_AUTO_ON_EXIT=true`, including while waiting on temperature probes. [Operations and recovery](USAGE_GUIDE.md)
- Fan duties with leading zeros are interpreted as decimal. Invalid or overflowing duty values are rejected before IPMI writes. Linux SMART readings fall back to a plausible NVMe or ATA value when an earlier temperature field is invalid. Docker health requires a recent successful cycle from the running auto controller. [Temperature sources](docs/TEMPERATURE_SOURCES.md) · [Service health](USAGE_GUIDE.md#查看服務狀態)
- The standard image uses Ubuntu 24.04 with optional local NVIDIA access. The TrueNAS Compose recipe stores settings and logs in a dataset. CI tests the built image, verifies it before publication, and checks anonymous downloads. [TrueNAS setup](docs/TRUENAS.md) · [Release checklist](docs/RELEASING.md)
- The license changes from MIT to MITNC-1.1 (MIT + No Capture), a source-available license. Copies already released under MIT stay under MIT. [License](LICENSE)

### Upgrading from v2.0.1

1. Keep the known-good image and matching configuration for rollback. Stop the old controller and confirm that Dell automatic fan control has resumed on the original iDRAC.
2. Review the current template and select your temperature sources explicitly. A mounted `/config/.env` supplies settings by default in the image. Existing Compose `env_file` or explicit environment variables take precedence.
   If you monitored NVMe with ESXi's local `esxcli` in v2.0.1, keep `DRIVE_DEVICE`, set `TEMPERATURE_SOURCES=esxi`, and configure `ESXI_HOST` and SSH authentication for v3. [ESXi source settings](docs/TEMPERATURE_SOURCES.md#built-in-sources)
3. Check thresholds and duties on your hardware. The template uses 65/70/75/80°C, 30/30/40/50/60% from idle to critical, and a 70% fail-safe duty. Interpolation is on by default. Set `FAN_SPEED_INTERPOLATION=false` for stepwise control with downshift hysteresis.
4. Run `validate` and `diagnose` with the selected image, verify fan writes and restoration under supervision, and observe the first automatic cycles. [Upgrade and rollback](USAGE_GUIDE.md#升級與回復)

## v2.0.1

Published on 2024-10-23. [Release notes](https://github.com/DF-wu/iDRACFanSpeedControl/releases/tag/v2.0.1) · [Changes since v2.0.1](https://github.com/DF-wu/iDRACFanSpeedControl/compare/v2.0.1...master)
