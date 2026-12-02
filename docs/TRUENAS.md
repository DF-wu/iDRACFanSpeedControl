# Install on TrueNAS SCALE

[繁體中文安裝摘要](#truenas-安裝摘要)

This recipe uses Docker Apps on TrueNAS SCALE 24.10 and later. Enable Apps and select an Apps pool first. The service connects directly to the iDRAC management address and has no Web UI or listening port of its own. [TrueNAS Custom Apps documentation](https://apps.truenas.com/managing-apps/installing-custom-apps/)

## Prepare a dataset and settings

Create a dataset for settings and logs, such as `tank/apps/idrac-fan-control`. Substitute your actual path for `/mnt/tank/apps/idrac-fan-control`. Restrict access to NAS administrators because the settings contain iDRAC credentials.

In TrueNAS Shell or an administrator SSH session, pull the image and open its setup menu. `latest` tracks the default branch. For a pull request preview, use its `pr-<number>` tag here and in the app YAML. Use `sudo` if the account needs it to access Docker.

~~~bash
image=ghcr.io/df-wu/idrac-fan-control:latest
dataset=/mnt/tank/apps/idrac-fan-control
sudo mkdir -p -m 700 "$dataset/config" "$dataset/logs" "$dataset/secrets"
sudo docker pull "$image"
sudo docker run --rm -it --network host \
  -v "$dataset/config:/config" -v "$dataset/secrets:/run/secrets:ro" \
  "$image" setup
~~~

Choose **Quick setup wizard**, enter the iDRAC connection settings, select **iDRAC sensors only** for the first run, and confirm the settings. Choose **Save and exit** to close the wizard. The wizard writes `$dataset/config/.env`. Add disks and GPUs after verifying this initial setup. [Source selection and fan curve](TEMPERATURE_SOURCES.md#choose-devices-with-the-setup-wizard)

Save the contents of the [TrueNAS Compose recipe](../deploy/truenas.compose.yml) as `compose.yml` in the dataset. Set the same image tag and update its absolute paths. Add the chosen disk and GPU mappings to the recipe. Existing App definitions can keep their `env_file` settings and mount paths when upgrading the image.

## Check the hardware from TrueNAS

In the TrueNAS Shell or an administrator SSH session, run the one-shot commands against the saved recipe. Use `sudo` if the account needs it to access Docker.

~~~bash
idrac_recipe=/mnt/tank/apps/idrac-fan-control/compose.yml
sudo docker compose -f "$idrac_recipe" run --rm --no-deps idrac-fan-control diagnose
~~~

If diagnostics succeed, keep the iDRAC UI open while you briefly set full fan speed and observe RPM.

~~~bash
sudo docker compose -f "$idrac_recipe" run --rm --no-deps idrac-fan-control manual 100
~~~

Run the restore command separately even if the preceding write fails. Confirm Dell automatic control before proceeding.

~~~bash
sudo docker compose -f "$idrac_recipe" run --rm --no-deps -e DRY_RUN=false \
  idrac-fan-control restore
~~~

## Install the app and observe the first cycles

1. In the TrueNAS UI, open **Apps → Discover Apps → ⋮ → Install via YAML**. Enter the name `idrac-fan-control`.
2. Paste the configured recipe into **Custom Config**. In the pasted YAML, change `command: [diagnose]` to `command: [auto]` and `restart: "no"` to `restart: unless-stopped`. Select **Save** to deploy. [TrueNAS YAML installation steps](https://apps.truenas.com/managing-apps/installing-custom-apps/#installing-via-yaml)
3. Open the app logs. Verify the first control cycle reports the expected sensors and fan percentage, then observe actual temperatures through your typical workloads. The persistent cycle log is in the dataset at `logs/fan_control.log`.

### View the live dashboard

After the first control cycle, open a TrueNAS Shell or an SSH terminal and run the dashboard from the saved Compose recipe. Use an image version that includes `monitor` in the recipe. The monitor reads the same dataset log as the app and exiting it leaves the app running.

~~~bash
idrac_recipe=/mnt/tank/apps/idrac-fan-control/compose.yml
sudo docker compose -f "$idrac_recipe" run --rm --no-deps idrac-fan-control monitor
~~~

Press Space to pause or resume the display and `q` to leave. For a single snapshot in scripts or a shell without a terminal, disable the Compose TTY and pass `--once`.

~~~bash
sudo docker compose -f "$idrac_recipe" run --rm --no-deps -T idrac-fan-control monitor --once
~~~

The recipe mounts the dataset’s `config` directory at `/config` and its `logs` directory at `/var/log/fan-control`. The default log resolves to `/mnt/tank/apps/idrac-fan-control/logs/fan_control.log` on TrueNAS. When using a different `LOG_DIR`, mount it in both the app YAML and the saved recipe so the dashboard can read it. [Dashboard troubleshooting](TROUBLESHOOTING.md#儀表板)

### Add disks or GPUs later

For each local disk you want the wizard to discover, pass `--device` to the setup container and add a matching Compose `devices` entry, such as `/dev/nvme1:/dev/nvme1`. For a local NVIDIA GPU, add `--gpus all` for discovery on a host with NVIDIA support and add the corresponding GPU settings to the app YAML. Keep the saved diagnostic recipe and the app YAML aligned. [Temperature source setup](TEMPERATURE_SOURCES.md)

#### Pin SSH host keys for remote sensors

For a GPU in a VM or a disk read from ESXi, collect each SSH server’s host public key from a trusted console or administrator. Verify its fingerprint and write the matching hostname or IP and public key to `$dataset/secrets/known_hosts`. Use the address configured in the controller. For a non-default SSH port, use the `[hostname]:port` form. The same read-only `secrets` mount supplies this file to setup, diagnostic, and app containers. [OpenSSH known_hosts format](https://man.openbsd.org/sshd#SSH_KNOWN_HOSTS_FILE_FORMAT)

Set these values in `$dataset/config/.env` before discovering or using remote sensors.

~~~dotenv
SSH_KNOWN_HOSTS_FILE=/run/secrets/known_hosts
SSH_STRICT_HOST_KEY_CHECKING=yes
~~~

If using key authentication for the remote login, place the client private key in the same secrets directory and configure its container path separately. Check `diagnose` before enabling the source in automatic control. [OpenSSH host key checking](https://man.openbsd.org/ssh_config#StrictHostKeyChecking)

## Stop, restore, or change image versions

1. Stop the app in **Apps** and wait for it to stop.
2. In the Shell, run the `restore` command from the saved recipe with `-e DRY_RUN=false`. Use the original iDRAC address and credentials if settings changed since the app started. Verify Dell automatic control in the original server’s iDRAC UI.
3. If you increase `COMMAND_TIMEOUT`, set `stop_grace_period` above twice that timeout to allow an in-flight fan write and the restore command to finish. [Stop timing details](../USAGE_GUIDE.md#停止與緊急復原)
4. Before updating, save the current YAML, `.env`, and working image tag or digest. Set `image:` in both the saved recipe and the app YAML to the chosen [published image](https://github.com/DF-wu/iDRACFanSpeedControl/pkgs/container/idrac-fan-control). Run the same one-shot checks before starting the app again.

## TrueNAS 安裝摘要

- 適用於使用 Docker Apps 的 TrueNAS SCALE 24.10 以上。先設定 Apps pool，再建立存放設定與日誌的 dataset，例如 `tank/apps/idrac-fan-control`。 [TrueNAS Apps 文件](https://apps.truenas.com/managing-apps/installing-custom-apps/)
- 用上方的 `docker run ... setup` 指令開啟精靈，儲存至 dataset 的 `config/.env`。將[安裝範本](../deploy/truenas.compose.yml)存成 `compose.yml`，填入相同映像版本並替換掛載路徑。選了磁碟或 GPU 時，也要在範本設定裝置存取。
- 在 Shell 執行上方的 `diagnose` 指令。確認唯讀檢查通過後，保持 iDRAC Web UI 開啟，用 `manual 100` 短暫測試風扇轉速，再執行 `restore` 確認能交還 Dell 控制。
- 開啟 **Apps → Discover Apps → ⋮ → Install via YAML**，貼上已修改路徑的範本。將貼上的 YAML 設為 `command: [auto]` 和 `restart: unless-stopped` 再儲存。查看 App logs 或 dataset 的 `logs/fan_control.log`，確認在實際負載下散熱正常。
- 啟用遠端 GPU 或 ESXi 之前，將已核對指紋的 SSH 主機公鑰存入 dataset 的 `secrets/known_hosts`，再設定 `SSH_KNOWN_HOSTS_FILE=/run/secrets/known_hosts` 和 `SSH_STRICT_HOST_KEY_CHECKING=yes`。 [遠端感測器的 SSH 設定](#pin-ssh-host-keys-for-remote-sensors)
- 完成第一個控制週期後，從 TrueNAS Shell 用儲存的 Compose 範本開啟唯讀儀表板。按 `q` 離開畫面，App 照常運作。若要取得一次性的文字快照，使用同一節的 `monitor --once` 指令。 [監看指令](#view-the-live-dashboard)
- 要復原時，先在 Apps 停止 App，再從 Shell 使用同一個 `compose.yml` 和原本的 iDRAC 位址、帳密執行 `restore`，最後在原伺服器的 iDRAC Web UI 確認。升級前保存原設定及映像版本，換映像時一併調整 App 和 Shell 檢查使用的 YAML。
