# iDRAC Fan Speed Control

**English** · [繁體中文](README.zh-TW.md) · [Container images](https://github.com/DF-wu/iDRACFanSpeedControl/pkgs/container/idrac-fan-control)

Adjust Dell PowerEdge fan speed from a temperature curve. The controller reads iDRAC sensors and can incorporate ESXi NVMe, Linux SMART, and local or remote NVIDIA GPU temperatures. It applies the curve to the hottest valid reading after source offsets.

## Try the terminal dashboard

Run `make monitor-demo` in a checkout to try the animated dashboard with simulated temperatures and fan duty. The demo needs no hardware or credentials. Press `d` to change the workload, `f` to simulate a sensor failure, or `q` to quit.

Run `make monitor` once the service is logging, or choose **Live dashboard** in `make tui`, to see the latest readings and recent trends. The live dashboard reads the cycle log. [Dashboard commands](USAGE_GUIDE.md#即時儀表板)

## Before you start

- Use a Docker host with the Compose plugin (`docker compose`) and access to iDRAC over UDP 623. On Docker-based TrueNAS SCALE, you can deploy through [Apps → Install via YAML](docs/TRUENAS.md).
- Enable **IPMI over LAN** in iDRAC and use an account permitted to send IPMI fan commands. Keep the management network private. [Dell iDRAC8 IPMI settings](https://www.dell.com/support/manuals/en-us/dell-idrac-service-module-2.0/idrac8_ug_pub-v1/ipmi-settings?guid=guid-6e42f563-a981-47b9-8d5a-7f0f9d52c2ef&lang=en-us)
- The maintainer tested a PowerEdge R730xd with iDRAC 8. OEM fan commands vary by iDRAC generation and firmware. Community tests report that iDRAC 9 firmware 3.34.34.34 and later reject these commands. [Community compatibility notes](https://github.com/tigerblue77/Dell_iDRAC_fan_controller_Docker#requirements)

## Quick start with iDRAC sensors

1. Clone the repository and make a private settings file.

   ~~~bash
   git clone https://github.com/DF-wu/iDRACFanSpeedControl.git
   cd iDRACFanSpeedControl
   install -m 600 .env.example .env
   ~~~

   Edit `.env` and replace `IDRAC_IP`, `IDRAC_ID`, and `IDRAC_PASSWORD` with your settings. Start with `TEMPERATURE_SOURCES=idrac`, `OPERATION_MODE=auto`, `DRY_RUN=false`, and `RESTORE_AUTO_ON_EXIT=true`. Use single quotes around passwords containing literal dollar signs. [Compose environment file syntax](https://docs.docker.com/compose/how-tos/environment-variables/variable-interpolation/#env-file-syntax)

2. Pull the image and check the connection and sensors.

   ~~~bash
   docker compose pull
   docker compose run --rm idrac-fan-control diagnose
   ~~~

   Look for `PASS` on iDRAC/IPMI, the iDRAC source, and the decision preview. `diagnose` reads temperatures and estimates duty without sending fan writes. IPMI read access and OEM fan write support need separate checks.

3. During a supervised maintenance window, keep the iDRAC UI open and confirm Dell automatic mode can be restored. Briefly command full fan speed, observe fan RPM, then restore. Run `restore` even if the test write fails.

   ~~~bash
   docker compose run --rm idrac-fan-control manual 100
   docker compose run --rm idrac-fan-control restore
   ~~~

   If either command fails or the hardware response differs from expectations, resolve it before enabling continuous control. Observe temperatures under your workloads and adjust the curve before leaving it unattended.

4. Start the service and watch temperatures and the selected fan speed.

   ~~~bash
   docker compose up -d
   docker compose logs -f idrac-fan-control
   ~~~

   Press Ctrl+C to leave the log viewer. The service continues running in the background.

## Stop and return control to Dell

Stop the service first so it cannot send another duty command after you restore. Confirm Dell automatic fan control and temperatures in the iDRAC UI.

~~~bash
docker compose stop idrac-fan-control
docker compose run --rm idrac-fan-control restore
~~~

With `RESTORE_AUTO_ON_EXIT=true`, a graceful stop attempts the same restore. Loss of connectivity or a forced kill can prevent it. `manual` and `once` leave the applied duty active until you restore. If temperatures are already unsafe, check the server from iDRAC or a physical console immediately. [Operations and recovery](USAGE_GUIDE.md)

## Next steps

- Add temperature inputs and choose which inputs are required. For example, with fail-safe enabled, `REQUIRED_TEMPERATURE_SOURCES=idrac` triggers the configured fail-safe if iDRAC has no usable temperature, even when another source is available. [Temperature source guide](docs/TEMPERATURE_SOURCES.md)
- Use `make tui` to edit settings interactively. [.env.example](.env.example)
- See [operations and upgrades](USAGE_GUIDE.md) for GPU setup, image pinning, fan curves, and routine commands. For errors and diagnostic output, see [troubleshooting](docs/TROUBLESHOOTING.md).
- Run `make test-container` to test changes with Docker and simulated inputs. [Controller design and research](docs/DESIGN.md)

[MIT license](LICENSE)
