# iDRAC Fan Control 故障排除

溫度或轉速異常時，先在 iDRAC Web UI 或實體主控台查看機器。停止持續控制的服務，再交還 Dell 自動控制。

~~~bash
image="$(docker inspect --format '{{.Image}}' idrac-fan-control)"
docker stop idrac-fan-control
docker run --rm --network host -e DRY_RUN=false \
  -v "$PWD/config:/config:ro" "$image" restore
~~~

從原安裝目錄執行。如果啟動後改過 iDRAC 位址或帳密，請改用保留的原設定，或從原伺服器的 iDRAC Web UI 還原。Compose 用戶請沿用當時的專案設定。 [復原指令](../USAGE_GUIDE.md#停止與緊急復原)

確認 Dell 自動控制已恢復。若連線中斷，先恢復管理網路或從機器端處理。TrueNAS Apps 請依 [TrueNAS 復原流程](TRUENAS.md#stop-restore-or-change-image-versions)停止 App 後重試還原。

## 先看這些輸出

~~~bash
docker run --rm --network host -v "$PWD/config:/config:ro" "$image" config
docker run --rm --network host -v "$PWD/config:/config:ro" "$image" validate
docker run --rm --network host -v "$PWD/config:/config:ro" \
  -v "$PWD/logs:/var/log/fan-control" "$image" diagnose
docker logs --tail 100 idrac-fan-control
tail -n 100 logs/fan_control.log
~~~

`config` 顯示設定摘要，`validate` 檢查所選運作模式的格式與依賴，`diagnose` 則實際讀取溫度來源並預覽曲線。如果要看到命令階段和來源細節，在 `.env` 暫時設 `LOG_LEVEL=DEBUG` 再重跑診斷。

| 症狀 | 檢查方式 |
| --- | --- |
| 設定提示缺少值或使用佔位值 | 確認掛載的 `config/.env` 由精靈儲存，再檢查 `IDRAC_IP`、`IDRAC_ID`、`IDRAC_PASSWORD` 及所選來源的設定。照 [.env.example](../.env.example) 查閱各欄位用途。 |
| iDRAC/IPMI 顯示 FAIL | 確認 IPMI over LAN 已開啟、UDP 623 可達、帳密正確。查看下方 IPMI 檢查。 |
| iDRAC/IPMI 顯示 SKIP，診斷以非零結束 | `DRY_RUN=true` 會略過實際 IPMI 探測。將它設為 `false` 並重跑 `diagnose` 以驗證連線。 |
| iDRAC 能讀取但風扇寫入被拒絕 | 確認帳號權限、機型和韌體是否支援 OEM 風扇指令。依快速開始的步驟執行受監督的手動測試與還原。 |
| 溫度來源顯示 FAIL | 來源沒有可用讀值。逐項查感測器過濾、裝置掛載、SSH 或 GPU 依賴。 |
| 出現 `failsafe` | 目前所有讀值都無效，或設定的必要來源缺少有效讀值。比對容器警告並修復來源。 |
| 容器顯示 `unhealthy` | 用 `docker exec idrac-fan-control fan-control.sh healthcheck` 查看原因。重啟後要等這次的自動控制完成第一輪。若一直無法完成，查看容器日誌中的 IPMI 寫入錯誤、來源逾時或掛載權限問題。 |
| 容器反覆重啟 | 從 `docker compose logs` 查看啟動時的驗證和權限錯誤。修正後先重新執行 `validate` 與 `diagnose`。 |
| 停止後仍是手動轉速 | 確認服務已停和 iDRAC 可達。重跑 `restore`，並在 iDRAC 確認還原。 |

## 儀表板

| 畫面或症狀 | 檢查方式 |
| --- | --- |
| `Waiting` | 等第一個控制週期寫入日誌。若已在運行，檢查 `LOG_FILE`、掛載路徑與讀取權限。把正在使用的日誌目錄掛載給儀表板，自訂檔名可用 `monitor --log PATH` 指定容器內的路徑。 |
| `Stale (Normal)` 或 `Stale (Fail-safe)` | 括號內是最後一筆紀錄的狀態。查看控制器是否仍在更新日誌，並檢查容器日誌中的感測器、IPMI 或寫入錯誤。過期門檻預設為 `CHECK_INTERVAL * 3 + COMMAND_TIMEOUT` 秒，由 `HEALTHCHECK_MAX_AGE` 調整。 |
| `Fail-safe` | 控制器記錄了保護轉速。查看容器日誌是哪個必要來源缺少讀值，或全部來源是否都沒有有效讀值。實際 RPM 可在 iDRAC Web UI 確認。 |
| 只印一次就退出 | `--once`、`TERM=dumb` 或無互動終端時會輸出單次快照。要持續更新，請在互動終端執行，並省略 `--once` 與 Compose 的 `-T`。 |
| `Resize terminal` 或圖形字元異常 | 將視窗放大到至少 38 欄、17 列。圖形字元無法正常顯示時，加上 `--ascii`。顏色難以辨識時，在映像名稱前加 Docker 參數 `-e NO_COLOR=1`。 |
| `Unknown command: setup` 或 `Unknown command: monitor` | 確認映像標籤，用 `docker pull "$image"` 取得已發布版本。 |

在 TrueNAS 上確認儲存的 Compose 範本與 App 掛載同一份日誌。 [TrueNAS 監看指令](TRUENAS.md#view-the-live-dashboard)

## 檢查 iDRAC 和感測器

查看原始機箱狀態與溫度感測器：

~~~bash
docker compose run --rm idrac-fan-control status
~~~

預設忽略 `no reading`、`disabled` 和 `not readable`。若要挑指定感測器，把實際感測器名稱放進 awk 正規表示式，例如：

~~~dotenv
IDRAC_SENSOR_INCLUDE_REGEX='^(Inlet Temp|Exhaust Temp|CPU[12] Temp)$'
~~~

Include 套用在原始感測器名稱，exclude 套用在轉成小寫的整行。修改後跑 `diagnose`，確認至少一筆讀值有效。

`diagnose` 使用 `mc info` 讀取 iDRAC 資訊。從控制器主機的網路檢查 UDP 623 與防火牆規則，並確認帳號與 `IPMI_INTERFACE=lanplus` 設定相符。若讀取成功但 OEM 寫入仍被拒絕，查看機型與韌體相容性，並確認帳號有權寫入。 [Dell iDRAC8 IPMI 設定](https://www.dell.com/support/manuals/en-us/dell-idrac-service-module-2.0/idrac8_ug_pub-v1/ipmi-settings?guid=guid-6e42f563-a981-47b9-8d5a-7f0f9d52c2ef&lang=en-us) · [社群相容性紀錄](https://github.com/tigerblue77/Dell_iDRAC_fan_controller_Docker#requirements)

## 檢查 ESXi、磁碟與 GPU

### ESXi NVMe

登入 ESXi 後用唯讀指令確認完整裝置 ID 和 `Drive Temperature` 欄位。

~~~bash
esxcli storage core device list
esxcli storage core device smart get -d '完整 DRIVE_DEVICE'
~~~

使用 SSH key 時，確認此帳號有權執行查詢，且 `ESXI_SSH_KEY` 指向容器內的唯讀掛載路徑，例如 `/run/secrets/esxi_ed25519`。

### Linux 磁碟

先從主機對實際裝置執行唯讀查詢，再確認容器掛載了同一裝置：

~~~bash
sudo smartctl -A -j /dev/nvme1
docker compose run --rm --entrypoint sh idrac-fan-control -c 'smartctl -A -j /dev/nvme1'
~~~

每個 `LINUX_DISK_DEVICES` 路徑都需要對應的 Compose `devices` 映射。SMART 健康狀態可能讓 smartctl 以非零狀態結束，控制器仍會採用 JSON 裡可用的溫度。 [Linux 磁碟來源](TEMPERATURE_SOURCES.md#linux-disk-behavior)

### NVIDIA GPU

本機 GPU 先在主機執行 `nvidia-smi`。若主機成功，檢查容器是否能看見 GPU：

~~~bash
docker compose -f docker-compose.yml -f docker-compose.gpu.yml run --rm \
  --entrypoint nvidia-smi idrac-fan-control
~~~

若容器指令失敗，確認主機的 NVIDIA Container Toolkit 與 Docker GPU 設定。使用 `remote_gpu` 時，從控制器網路測試 SSH，並確認帳號在非互動登入時仍可找到 `nvidia-smi`。 [遠端 GPU 設定](TEMPERATURE_SOURCES.md#truenas-cd6-plus-remote-gpu-vms)

## 診斷與健康檢查的差別

`diagnose` 逐一檢查所有啟用來源。只要有一個來源完全沒有有效讀值，這次診斷就會失敗。執行自動控制時，`REQUIRED_TEMPERATURE_SOURCES` 中任一來源失聯會讓該次決策失敗。`FAILSAFE_ON_ERROR=true` 時會使用 `FAILSAFE_FAN_SPEED`。設為 `false` 時會保留先前套用的占空比。多裝置來源的單一裝置失敗會寫警告，至少一筆有效讀值即可滿足該來源。

健康檢查讀取目前的 `auto` 程序完成週期後寫出的狀態檔，與儀表板使用的歷史日誌獨立。預設有效時間為 `CHECK_INTERVAL * 3 + COMMAND_TIMEOUT` 秒。修改 `HEALTHCHECK_MAX_AGE` 後需重新啟動程序。完成保護轉速的週期也算健康。請留意日誌中的 `failsafe` 和還原失敗訊息，並從 iDRAC 查看實際溫度與 RPM。

自訂掛載時，請讓控制器能在日誌所在目錄建立及更新 `fan_control.log.health`。若自訂 `LOG_FILE`，狀態檔名會接在該檔名後加上 `.health`。

## 回報問題

請附伺服器型號、iDRAC 韌體版本、映像版本、`config` 與 `diagnose` 輸出，以及錯誤發生前後的容器日誌。分享之前請遮蔽主機名稱、管理位址和 service tag，並移除憑證與私鑰。
