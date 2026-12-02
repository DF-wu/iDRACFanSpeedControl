# Temperature sources

[繁體中文](../USAGE_GUIDE.md#用設定精靈選擇溫度來源)

## Choose devices with the setup wizard

From the directory holding your configuration, run the image with `setup` and select **Quick setup wizard**. Enter the iDRAC settings, choose a source preset or custom list, then select devices by entering comma-separated numbers. Enter device paths or GPU UUIDs manually if discovery is unavailable. [Docker quick start](../README.md#quick-start)

| Source | What the controller reads |
| --- | --- |
| `idrac` | IPMI temperature sensors from the iDRAC management address. Use the include or exclude settings to filter sensors. |
| `linux_disk` | SMART temperatures from the selected `/dev` paths on the controller host. Discovery uses `smartctl` and can preview readable temperatures. |
| `gpu` | GPU temperatures exposed by the NVIDIA driver on the controller host. The wizard displays devices from `nvidia-smi` and saves the selection by UUID. |
| `esxi` | SMART temperature from the configured ESXi storage device through SSH and `esxcli`. |
| `remote_gpu` | NVIDIA GPU temperatures over SSH. After configuring the hosts, use the optional inventory step to pick individual GPUs on those hosts. |

Confirm the device list, offsets, required sources, and fan curve before saving to `config/.env`. Use the same device options for `setup`, `diagnose`, and `auto`. Run `validate` and the read-only `diagnose` before turning on continuous control.

### How the readings drive the fans

Each cycle checks the selected sensors for usable temperature readings. For local disks and GPUs, including remote GPUs, the controller subtracts each source's configured offset in Celsius and floors the result at 0°C. iDRAC and ESXi readings use their reported temperatures. The highest adjusted value drives the configured fan curve.

For example, iDRAC reports 64°C, a disk reports 55°C, and a GPU reports 88°C. With the disk offset at 0°C and the GPU offset at 15°C, the decision temperature is `max(64, 55, 88 − 15) = 73°C`. The default linear curve interpolates between 40% at 70°C and 50% at 75°C, so the controller commands **46%** duty. The iDRAC UI shows actual fan RPM.

The required-source list applies per source. If `linux_disk` is required and three disks are selected, one usable disk reading satisfies that source. When any required source has no usable reading, or every source lacks a usable reading, an enabled fail-safe supplies `FAILSAFE_FAN_SPEED`.

### Discovery and runtime access

- The image includes `smartctl` and `jq`. Pass `--device /dev/nvme1:/dev/nvme1` for each disk you want the wizard or controller to read. A drive in standby may have no temperature preview. Some RAID controllers need a controller-specific disk selector, which the wizard skips. [smartctl manual](https://github.com/smartmontools/smartmontools/blob/main/src/smartctl.8.in) · [Compose devices](https://docs.docker.com/reference/compose-file/services/#devices)
- `GPU_DEVICES` accepts NVIDIA UUIDs separated by commas. `REMOTE_GPU_DEVICES` accepts comma-separated `host/GPU-UUID` pairs. An empty list uses all visible GPUs for that source. With an explicit remote list, the controller reads only hosts and UUIDs included in the list. [NVIDIA System Management Interface](https://docs.nvidia.com/deploy/nvidia-smi/index.html)
- Local GPU containers need NVIDIA drivers and NVIDIA Container Toolkit on the host. Pass `--gpus all` to the setup and controller containers, or use `docker-compose.gpu.yml` with an existing Compose deployment. The selected UUIDs determine which visible GPUs contribute readings. [Docker GPU support](https://docs.docker.com/compose/how-tos/gpu-support/)
- For remote inventory and continuous SSH reads, mount the key directory with `-v "$PWD/secrets:/run/secrets:ro"` on both containers. Enter `/run/secrets/<key-name>` as the key path. Store the verified server key in `secrets/known_hosts` and set `SSH_KNOWN_HOSTS_FILE=/run/secrets/known_hosts` and `SSH_STRICT_HOST_KEY_CHECKING=yes`. The remote host supplies `nvidia-smi` or `esxcli`. [OpenSSH host-key settings](https://man.openbsd.org/ssh_config#UserKnownHostsFile)

For example, open setup with one local SMART disk and NVIDIA GPU access. Use the same image selected in the quick start.

~~~bash
docker run --rm -it --network host -v "$PWD/config:/config" \
  --device /dev/nvme1:/dev/nvme1 --gpus all "$image" setup
~~~

Before starting `auto`, use the image’s `config` command to check **Local GPU devices** and **Remote GPU devices**.

## Controller interface

The controller treats every temperature provider through the same interface. `collect_temperature_readings` and `diagnose_mode` never branch on a source ID; they call the registered source methods instead.

## Interface contract

Register a source ID in `TEMPERATURE_SOURCE_IDS`, then implement these Bash functions in `src/FanControlWithEsxiSmart.sh`:

```text
temperature_source_<id>_validate() { ...; }
temperature_source_<id>_collect() { ...; }
temperature_source_<id>_adjust() { ...; }
```

- `validate` checks required configuration and runtime commands. It returns nonzero on an invalid setup.
- `collect` prints one or more tab-separated records and returns zero when at least one reading is valid.
- `adjust` receives one integer Celsius value and prints the integer used by the fan curve.

Each collection record has this format:

```text
source_id<TAB>sensor_label<TAB>raw_temperature_celsius
```

Labels must not contain tabs or newlines. A source must reject missing, malformed, or unsupported readings instead of emitting `0`. The controller applies every source's `adjust` method, logs both raw and adjusted values when they differ, and selects the highest adjusted temperature.

`temperature_source_interface_complete` checks the contract during validation. The supported source list is an allowlist, so an environment value cannot invoke an arbitrary shell function.

## Built-in sources

| ID | Provider | Adjustment |
| --- | --- | --- |
| `idrac` | All readable `ipmitool sdr type Temperature` sensors | None |
| `esxi` | One ESXi storage device queried through SSH and `esxcli` | None |
| `gpu` | Visible or selected local NVIDIA GPUs queried with `nvidia-smi` | `GPU_TEMP_OFFSET` |
| `linux_disk` | One or more local Linux devices queried with `smartctl -A -j` | `LINUX_DISK_TEMP_OFFSET` |
| `remote_gpu` | Visible or selected NVIDIA GPUs on configured Linux hosts, queried through SSH | `REMOTE_GPU_TEMP_OFFSET` |

## Linux disk behavior

Set `LINUX_DISK_DEVICES` to comma-separated `/dev` paths. Each path must contain only regular device-name components; the controller rejects empty, `.` and `..` components to prevent traversal outside `/dev`. Nested paths such as `/dev/disk/by-id/...` remain valid. For NVMe, prefer the controller node such as `/dev/nvme1`; namespace paths such as `/dev/nvme1n1` also work when smartctl supports them.

The parser takes the first plausible temperature from smartctl's generic `temperature.current`, the NVMe health log, or the ATA temperature attributes, in that order. Each candidate must be within −20 to 150°C before rounding. A valid temperature is usable even when smartctl's exit status reports disk health bits. A timeout, invalid JSON, inaccessible device, or absent temperature fails that device only. Set `LINUX_DISK_NOCHECK=standby` to avoid waking sleeping SATA/SAS disks. Keep the default `never` for always-on devices such as the CD6.

The source requires `smartctl`, `jq`, and `timeout`. The container image includes them. Containers also need an explicit device mapping for every configured disk:

```yaml
services:
  idrac-fan-control:
    devices:
      - /dev/nvme1:/dev/nvme1
```

Grant access only to selected devices. Raw disk access is sensitive even though this controller invokes only the read-only `smartctl -A -j` query.

## TrueNAS CD6 plus remote GPU VMs

The following configuration combines a TrueNAS-hosted Kioxia CD6 with GPUs in two Linux VMs:

```dotenv
TEMPERATURE_SOURCES=linux_disk,remote_gpu

LINUX_DISK_DEVICES=/dev/nvme1
LINUX_DISK_TEMP_OFFSET=0
LINUX_DISK_NOCHECK=never

REMOTE_GPU_HOSTS=gpu-vm-1,gpu-vm-2
REMOTE_GPU_USERNAME=monitor
REMOTE_GPU_PASSWORD=
REMOTE_GPU_SSH_KEY=/run/secrets/gpu_vms_ed25519
REMOTE_GPU_SSH_PORT=22
REMOTE_GPU_TEMP_OFFSET=15
```

Each remote host must have `nvidia-smi` in its non-interactive SSH `PATH`. Use a restricted monitoring account and SSH key where practical. With no GPU filter, the temperature query is:

```bash
nvidia-smi --query-gpu=index,temperature.gpu --format=csv,noheader,nounits
```

Run `validate`, then `diagnose`. A healthy result includes one `source:linux_disk` row, one combined `source:remote_gpu` row, and a decision preview. A multi-device source passes when at least one configured target returns a usable reading. The controller logs a warning for failed targets. `diagnose` returns nonzero if any enabled source has no usable readings.

In automatic control, `REQUIRED_TEMPERATURE_SOURCES` is a comma-separated subset of `TEMPERATURE_SOURCES`. During a cycle, each required source must supply at least one usable reading after plausibility and offset checks. If any required source has none, or no valid readings remain at all, the controller uses the configured fail-safe when enabled. Leave `REQUIRED_TEMPERATURE_SOURCES` empty to keep calculating from the remaining usable readings when individual sources fail. In the example, set `REQUIRED_TEMPERATURE_SOURCES=linux_disk,remote_gpu` if the CD6 and GPU source both need to contribute. This checks the presence of a usable reading per source. The remote GPU source can still pass with one of the two VMs offline.

## Upstream references

- [smartctl manual](https://github.com/smartmontools/smartmontools/blob/main/src/smartctl.8.in): Linux device forms, JSON output, and exit-status bitmask.
- [Docker Compose service `devices`](https://docs.docker.com/reference/compose-file/services/#devices): host-to-container device mapping syntax.
- [NVIDIA System Management Interface](https://docs.nvidia.com/deploy/nvidia-smi/index.html): selective GPU queries, CSV formatting, and Celsius temperature fields.
- [TrueNAS 25.10 disk API](https://api.truenas.com/v25.10/api_methods_disk.html): platform disk inventory and temperature methods used for deployment cross-checks.
