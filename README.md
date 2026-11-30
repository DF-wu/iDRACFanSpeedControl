# iDRAC Fan Speed Control

**English** · [繁體中文](README.zh-TW.md) · [Container images](https://github.com/DF-wu/iDRACFanSpeedControl/pkgs/container/idrac-fan-control)

Adjust Dell PowerEdge fan speed from a temperature curve. The controller reads iDRAC sensors and can incorporate ESXi NVMe, Linux SMART, and local or remote NVIDIA GPU temperatures. It applies the curve to the hottest valid reading after source offsets.

## Try the terminal dashboard

From the project directory, start the animated demo in a terminal. It runs on simulated data without iDRAC credentials.

~~~bash
make monitor-demo
~~~

Press `d` to change the workload, `f` to simulate sensor loss, Space to pause or resume, and `q` to quit.

Once the controller is logging, run `make monitor` or choose **Live dashboard** in `make tui`. Both open a read-only view of the control-cycle log. [Dashboard guide](docs/MONITOR.md)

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

## Choose disks and GPUs with the setup wizard

Run `make tui` and select **Quick setup wizard**. Choose your temperature sources, then pick from the SMART disks and NVIDIA GPUs the wizard can read. The review shows the selected devices, how their temperatures drive the fan curve, and which missing sources would trigger fail-safe. [Setup wizard and worked example](docs/TEMPERATURE_SOURCES.md#choose-devices-with-the-setup-wizard)

## Next steps

- See [.env.example](.env.example) for all settings, including required temperature sources.
- See [operations and upgrades](USAGE_GUIDE.md) for GPU setup, image pinning, fan curves, and routine commands. For errors and diagnostic output, see [troubleshooting](docs/TROUBLESHOOTING.md).
- Run `make test-container` to test changes with Docker and simulated inputs. [Controller design and research](docs/DESIGN.md)

[MIT license](LICENSE)
