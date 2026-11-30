# iDRAC Fan Speed Control

**English** · [繁體中文](README.zh-TW.md) · [Public container images](https://github.com/DF-wu/iDRACFanSpeedControl/pkgs/container/idrac-fan-control)

Control Dell PowerEdge fans using iDRAC temperature sensors, ESXi NVMe SMART, Linux disks, or NVIDIA GPUs. Set up, diagnose, monitor, and run the controller from the same image.

## Quick start with Docker

Use a Linux Docker host that can reach iDRAC over UDP 623. Enable **IPMI over LAN** and use an account with permission to control the fans. The maintainer tested a PowerEdge R730xd with iDRAC 8. OEM fan commands vary with model and firmware, and community tests report that iDRAC 9 firmware 3.34.34.34 and later reject these commands. [Dell iDRAC8 IPMI settings](https://www.dell.com/support/manuals/en-us/dell-idrac-service-module-2.0/idrac8_ug_pub-v1/ipmi-settings?guid=guid-6e42f563-a981-47b9-8d5a-7f0f9d52c2ef&lang=en-us) · [Community compatibility notes](https://github.com/tigerblue77/Dell_iDRAC_fan_controller_Docker#requirements)

1. **Pull the image and open setup.** Run these commands from a directory where you want to keep your settings and logs. For previews published from this repository’s pull requests, use the corresponding `pr-<number>` tag.

   ~~~bash
   image=ghcr.io/df-wu/idrac-fan-control:latest
   docker pull "$image"
   mkdir -p -m 700 config logs
   docker run --rm -it --network host \
     -v "$PWD/config:/config" "$image" setup
   ~~~

   Choose **Quick setup wizard**, enter your iDRAC details, choose **iDRAC sensors only**, and save. The wizard writes `config/.env` with mode `600`. Keep that file private. For disk or GPU monitoring, pass the required devices when you open setup. [Device discovery and mappings](docs/TEMPERATURE_SOURCES.md#discovery-and-runtime-access)

2. **Check the connection and temperature readings.** Look for `PASS` on the iDRAC connection, each enabled source, and the decision preview.

   ~~~bash
   docker run --rm --network host -v "$PWD/config:/config:ro" "$image" diagnose
   ~~~

3. **Verify manual control and restore.** Keep the iDRAC UI open during a supervised maintenance window. Briefly command full fan speed and observe RPM. Run `restore` even if the test write fails, and verify Dell automatic control in iDRAC before proceeding.

   ~~~bash
   docker run --rm --network host -v "$PWD/config:/config:ro" "$image" manual 100
   docker run --rm --network host -v "$PWD/config:/config:ro" "$image" restore
   ~~~

4. **Start the controller.** Check the first fan decision and observe temperatures under normal load before leaving it unattended.

   ~~~bash
   docker run -d --name idrac-fan-control --restart unless-stopped \
     --stop-timeout 120 --network host \
     -v "$PWD/config:/config:ro" -v "$PWD/logs:/var/log/fan-control" \
     "$image" auto
   docker logs -f idrac-fan-control
   ~~~

   Press Ctrl+C to exit the log viewer.

## Watch or stop the controller

Open the live dashboard from the same directory. To try it on simulated data, run `docker run --rm -it "$image" monitor --demo`.

~~~bash
docker run --rm -it -v "$PWD/config:/config:ro" \
  -v "$PWD/logs:/var/log/fan-control:ro" "$image" monitor
~~~

Stop the service before restoring Dell automatic control. Check the resulting fan mode and temperatures in iDRAC.

~~~bash
docker stop idrac-fan-control
docker run --rm --network host -v "$PWD/config:/config:ro" "$image" restore
~~~

## Deployment guides

- Set up a TrueNAS SCALE Custom App with persistent dataset paths. [TrueNAS guide](docs/TRUENAS.md)
- Keep an existing Compose service and its environment file when upgrading the image. [Upgrade and rollback](USAGE_GUIDE.md#升級與回復)
- Choose disks and GPUs, set offsets, and learn how fan duty is calculated. [Temperature source guide](docs/TEMPERATURE_SOURCES.md)
- Read the live dashboard and diagnose setup problems. [Dashboard guide](docs/MONITOR.md) · [Troubleshooting](docs/TROUBLESHOOTING.md)

[MIT license](LICENSE)
