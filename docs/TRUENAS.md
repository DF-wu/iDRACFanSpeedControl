# Install on TrueNAS SCALE

[繁體中文安裝摘要](#truenas-安裝摘要)

This recipe uses Docker Apps on TrueNAS SCALE 24.10 and later. Enable Apps and select an Apps pool first. The service connects directly to the iDRAC management address and has no Web UI or listening port of its own. [TrueNAS Custom Apps documentation](https://apps.truenas.com/managing-apps/installing-custom-apps/)

## Prepare a dataset and settings

1. Create a dataset for the app settings and logs, such as `tank/apps/idrac-fan-control`. The examples use `/mnt/tank/apps/idrac-fan-control`. Substitute your actual path everywhere.
2. Copy [.env.example](../.env.example) to `.env` in the dataset. Set the file permissions to `600` and restrict dataset access to NAS administrators. Fill in the iDRAC address, username and password. Start with `TEMPERATURE_SOURCES=idrac`, `OPERATION_MODE=auto`, `DRY_RUN=false`, and `RESTORE_AUTO_ON_EXIT=true`.
3. Create `logs` and `secrets` directories in the dataset. Save the [TrueNAS Compose recipe](../deploy/truenas.compose.yml) in the dataset as `compose.yml`. Update all three absolute paths in that file. Keep credentials in `.env` so the YAML can be edited and shared separately.

To select disks or NVIDIA GPUs interactively, run the wizard from a project checkout on the TrueNAS host. Pass the dataset's `.env` path and select **Quick setup wizard**.

~~~bash
bash src/fan-control-tui.sh --config /mnt/tank/apps/idrac-fan-control/.env
~~~

Add the selected devices to the saved YAML before running diagnostics. Local discovery sees the devices available to the shell where the wizard runs. GPU passthrough to Linux VMs can use the remote GPU source over SSH. [Source selection and fan curve](TEMPERATURE_SOURCES.md#choose-devices-with-the-setup-wizard)

## Check the hardware from TrueNAS

In the TrueNAS Shell or an administrator SSH session, run the one-shot commands against the saved recipe. Use `sudo` if the account needs it to access Docker.

~~~bash
idrac_recipe=/mnt/tank/apps/idrac-fan-control/compose.yml
sudo docker compose -f "$idrac_recipe" run --rm --no-deps idrac-fan-control diagnose
~~~

If diagnostics succeed, keep the iDRAC UI open while you briefly set full fan speed and observe RPM. Run `restore` even if the write fails, and confirm Dell automatic control before proceeding.

~~~bash
sudo docker compose -f "$idrac_recipe" run --rm --no-deps idrac-fan-control manual 100
sudo docker compose -f "$idrac_recipe" run --rm --no-deps idrac-fan-control restore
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

The recipe loads `/mnt/tank/apps/idrac-fan-control/.env` and mounts its `logs` directory at `/var/log/fan-control`. The default log resolves to `/mnt/tank/apps/idrac-fan-control/logs/fan_control.log` on TrueNAS. When using a different `LOG_DIR`, mount it in both the app YAML and the saved recipe so the dashboard can read it. [Dashboard troubleshooting](TROUBLESHOOTING.md#儀表板)

### Add disks or GPUs later

For local disks, add a Compose `devices` entry for each configured path, such as `/dev/nvme1:/dev/nvme1`. For GPUs in a VM, use `remote_gpu` and put the SSH key in the dataset's `secrets` directory. Apply the same source settings and device mappings to the saved YAML and the app YAML so diagnostics use the deployed configuration. [Temperature source setup](TEMPERATURE_SOURCES.md)

## Stop, restore, or change image versions

1. Stop the app in **Apps** and wait for it to stop.
2. In the Shell, run the `restore` command from the saved recipe and verify Dell automatic control in the iDRAC UI.
3. If you increase `COMMAND_TIMEOUT`, set `stop_grace_period` above twice that timeout to allow an in-flight fan write and the restore command to finish. [Stop timing details](../USAGE_GUIDE.md#停止與緊急復原)
4. Before updating, save the current YAML, `.env`, and working image tag or digest. Set `image:` in both the saved recipe and the app YAML to the chosen [published image](https://github.com/DF-wu/iDRACFanSpeedControl/pkgs/container/idrac-fan-control). Run the same one-shot checks before starting the app again.

## TrueNAS 安裝摘要

- 適用於使用 Docker Apps 的 TrueNAS SCALE 24.10 以上。先設定 Apps pool，再建立存放設定與日誌的 dataset，例如 `tank/apps/idrac-fan-control`。 [TrueNAS Apps 文件](https://apps.truenas.com/managing-apps/installing-custom-apps/)
- 將 [.env.example](../.env.example) 複製為 dataset 內的 `.env` 並設權限為 `600`。填寫 iDRAC 帳密與位址，先用 `TEMPERATURE_SOURCES=idrac`、`OPERATION_MODE=auto`、`DRY_RUN=false`、`RESTORE_AUTO_ON_EXIT=true`。建立 `logs`、`secrets` 目錄，將[安裝範本](../deploy/truenas.compose.yml)存成 `compose.yml`，並替換範本的三個絕對路徑。
- 在 Shell 執行上方的 `diagnose` 指令。確認唯讀檢查通過後，保持 iDRAC Web UI 開啟，用 `manual 100` 短暫測試風扇轉速，再執行 `restore` 確認能交還 Dell 控制。
- 開啟 **Apps → Discover Apps → ⋮ → Install via YAML**，貼上已修改路徑的範本。將貼上的 YAML 設為 `command: [auto]` 和 `restart: unless-stopped` 再儲存。查看 App logs 或 dataset 的 `logs/fan_control.log`，確認在實際負載下散熱正常。
- 完成第一個控制週期後，從 TrueNAS Shell 用儲存的 Compose 範本開啟唯讀儀表板。按 `q` 離開畫面，App 照常運作。若要取得一次性的文字快照，使用同一節的 `monitor --once` 指令。 [監看指令](#view-the-live-dashboard)
- 要復原時，先在 Apps 停止 App，再從 Shell 使用同一個 `compose.yml` 執行 `restore`，最後在 iDRAC Web UI 確認。升級前保存原設定及映像版本，換映像時一併調整 App 和 Shell 檢查使用的 YAML。
