# Controller design

A Dell PowerEdge running TrueNAS, ESXi, or Linux can expose temperatures through iDRAC, drive SMART, and NVIDIA tools. The controller combines those readings into a single fan duty for iDRAC. Keeping the decision path in one controller lets Docker, the command line, and the configuration TUI use the same behavior.

## What similar projects do

| Project | Design used here |
| --- | --- |
| [Tigerblue77 Dell iDRAC fan controller](https://github.com/tigerblue77/Dell_iDRAC_fan_controller_Docker) | Separate observation from fan writes. Verify reads first and give the stop path time to return control to Dell. |
| [Rack Fan Control](https://github.com/ST-DEVPT/rack-fan-control#quick-start) | Surface detected sensors early and verify manual-write support separately. The controller provides a read-only CLI check for the same workflow. |
| [Only Fan Controller](https://github.com/sethpjohnson/only-fan-controller#safety) | Treat failed IPMI writes as uncertainty about actuator state. Attempt to return to Dell automatic control and invalidate the cached duty. |
| [dellfanctl](https://github.com/ComputerComa/dellFanCrtl#safety-notes) | Handle missing temperature data explicitly. This controller uses an operator-selected list of required sources and the existing configurable fail-safe duty. |
| [CoolerControl](https://docs.coolercontrol.org/cooling/functions#advanced-hysteresis) | Use downshift hysteresis to avoid oscillation in stepwise curves while allowing immediate increases. The existing interpolation mode remains available. |

Dell documents firmware-managed thermal settings, including fan speed offsets. This controller's manual fan control uses OEM IPMI commands whose availability depends on the PowerEdge model and iDRAC firmware. Successful authentication and temperature reads establish the prerequisites for a supervised write test. [Dell thermal settings](https://www.dell.com/support/kbdoc/en-us/000257346/poweredge-how-to-change-the-fan-speed-offset) · [Firmware compatibility reports](https://github.com/tigerblue77/Dell_iDRAC_fan_controller_Docker#compatibility)

## Temperature and fan commands

1. Each configured source produces labeled Celsius readings. The controller checks plausible sensor values and applies per-source offsets. The same filter runs during diagnostics.
2. Each required source must contribute at least one usable reading per cycle. The check covers sources such as `linux_disk` as a group. A failed disk alongside a readable disk still yields a source reading.
3. The highest adjusted reading selects the curve duty. Missing required readings or a complete loss of usable readings selects the fail-safe duty when enabled. The required list defaults to empty for existing configurations.
4. The controller sends IPMI writes when its cached duty differs from the target. A failure in either the manual-enable or duty write triggers an attempt to restore Dell automatic mode and clears the cache. The next successful cycle applies its duty again, including when the decision returns to the last successful value.
5. The control log records completed normal and fail-safe cycles for the dashboard. Docker health checks that the current automatic controller has completed a successful cycle within the configured freshness window. A successful fail-safe cycle counts. Confirm the actual fan mode and RPM on the iDRAC when commissioning or investigating cooling behavior.

## Shutdown and deployment

Bash defers a signal trap until a foreground command returns. The controller waits on temperature collection and the poll interval as background jobs. A stop can abandon a read-only probe and start restoration. Fan writes stay in the main process, so a stop waits for an in-flight write before attempting to restore Dell control. Compose allows two minutes by default. Set the grace period above twice `COMMAND_TIMEOUT`, with some margin for cleanup. A forced kill or unavailable iDRAC can leave a previously applied manual duty active. [GNU Bash signal handling](https://www.gnu.org/software/bash/manual/html_node/Signals.html) · [Docker Compose stop grace period](https://docs.docker.com/reference/compose-file/services/#stop_grace_period)

The base image contains IPMI, SSH, and SMART tools. NVIDIA Container Toolkit supplies `nvidia-smi` for the opt-in local GPU configuration. TrueNAS uses a Compose example with absolute dataset paths and an initial `diagnose` command. [Docker GPU access](https://docs.docker.com/engine/containers/gpu/) · [TrueNAS Custom Apps](https://apps.truenas.com/managing-apps/installing-custom-apps/)
