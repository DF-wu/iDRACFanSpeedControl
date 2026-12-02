# iDRAC Fan Control 維運手冊

首次部署請先完成唯讀診斷、風扇寫入與還原測試。 [快速開始](README.zh-TW.md#快速開始) · [TrueNAS 指南](docs/TRUENAS.md)

## 查看服務狀態

以下 Docker 指令使用安裝時選定的映像與目錄。Compose 使用者可執行 `docker compose ps` 和 `docker compose logs --tail 100 idrac-fan-control`。

~~~bash
docker ps --filter name=idrac-fan-control
docker logs --tail 100 idrac-fan-control
tail -n 100 logs/fan_control.log
~~~

`fan_control.log` 記錄控制週期的狀態、決策溫度、速度和感測來源。Docker 健康檢查要求目前執行的 `auto` 程序近期成功完成一輪控制。完成保護轉速的週期也算健康，感測器狀態請看日誌，實際風扇 RPM 請在 iDRAC 查看。遇到 `unhealthy` 時，可用 `docker exec idrac-fan-control fan-control.sh healthcheck` 查看原因。 [故障排除](docs/TROUBLESHOOTING.md)

## 即時儀表板

控制器寫入第一筆週期紀錄後，在安裝目錄開啟儀表板。Compose 服務可用 `docker compose run --rm --no-deps idrac-fan-control monitor`。設定容器有掛載同一份日誌時，也可在 `setup` 選 **Live dashboard**。

~~~bash
image="$(docker inspect --format '{{.Image}}' idrac-fan-control)"
docker run --rm -it -v "$PWD/config:/config:ro" \
  -v "$PWD/logs:/var/log/fan-control:ro" "$image" monitor
~~~

趨勢圖每個點代表一輪控制紀錄，最新的點在右側。`Decision temp` 是套用各來源偏移量後的最高有效溫度。`Fan duty` 是控制器記錄的占空比，實際 RPM 可在 iDRAC Web UI 查看。

| 畫面狀態 | 如何判讀 |
| --- | --- |
| `Normal` | 最近一筆有效紀錄來自正常控制週期。 |
| `Fail-safe` | 最近一筆紀錄使用保護轉速。到控制器日誌查看哪個溫度來源失聯或回報無效。 |
| `Stale` | 日誌最後修改時間已超過新鮮度門檻，畫面保留最近一次的數值。 |
| `Waiting` | 指定路徑還沒有可讀的完整週期紀錄。 |

`HEALTHCHECK_MAX_AGE` 可調整過期門檻，單位為秒。設為 `0` 或未設定時，門檻為 `CHECK_INTERVAL × 3 + COMMAND_TIMEOUT`。 [故障排除](docs/TROUBLESHOOTING.md)

空白鍵可暫停或繼續，`q` 離開畫面。執行 `docker run --rm -it "$image" monitor --demo` 可試玩。按 `d` 切換負載，`f` 模擬感測器失聯或恢復。互動畫面至少需要 38 欄、17 列。圖形字元顯示異常時，把 `--ascii` 加在 `monitor` 後方。需要關閉顏色時，在映像名稱之前加 `-e NO_COLOR=1`。

`--once` 可輸出單次快照。若使用自訂日誌路徑，可加 `--log` 指定容器內的檔案。 [完整儀表板說明](docs/MONITOR.md) · [TrueNAS 監看指令](docs/TRUENAS.md#view-the-live-dashboard)

## 運作模式與指令

將要執行的指令接在映像名稱後面。以下用安裝時的設定目錄執行診斷。既有 Compose 服務可用 `docker compose run --rm idrac-fan-control diagnose`。`setup` 以掛載的 `/config/.env` 編輯及儲存設定。執行中的控制器與個別 CLI 指令以 `-e` 或 Compose `env_file` 傳入的環境變數為優先，再從掛載檔補齊其餘欄位。

~~~bash
docker run --rm --network host -v "$PWD/config:/config:ro" \
  -v "$PWD/logs:/var/log/fan-control" "$image" diagnose
~~~

| 指令 | 行為 |
| --- | --- |
| `setup` | 開啟終端機設定選單，將設定儲存在可寫入的 `/config/.env` |
| `config` | 顯示目前設定摘要及憑證設定狀態 |
| `validate` | 驗證設定格式、佔位值與選用的依賴 |
| `diagnose` | 唯讀檢查 iDRAC、各來源與預計套用的轉速 |
| `status` | 讀取 iDRAC 機箱與溫度感測器 |
| `monitor` | 從掛載的週期日誌顯示唯讀儀表板 |
| `once` | 執行一次溫度決策並寫入風扇速度 |
| `manual 100` | 設定指定百分比，範圍 1–100。沒有參數時可用 `MANUAL_FAN_SPEED` |
| `restore` | 將風扇交回 Dell 自動控制 |
| `auto` | 持續監測溫度並依曲線控制風扇 |
| `healthcheck` | 檢查目前的 `auto` 程序及最近一次成功週期。請在執行中的控制器容器內使用 |

`manual` 和 `once` 執行後會保留已套用的速度。執行前先停掉持續控制的服務，完成後以 `restore` 交還控制。設定 `DRY_RUN=true` 時，程式只列印預計執行的 IPMI 指令。`diagnose` 會將 IPMI 連線標為 `SKIP`，並以非零狀態結束。

## 停止與緊急復原

溫度或轉速異常時，從 iDRAC Web UI 或主控台查看實機。同一台 iDRAC 只應由一個控制器寫入風扇設定。停止控制器後，用該控制器原先使用的 iDRAC 位址與帳密執行 `restore`，確認 Dell 自動控制已恢復。

~~~bash
image="$(docker inspect --format '{{.Image}}' idrac-fan-control)"
docker stop idrac-fan-control
docker run --rm --network host -e DRY_RUN=false \
  -v "$PWD/config:/config:ro" "$image" restore
~~~

如果之前用 Docker `--env-file` 傳入憑證，還原時沿用該檔案，並在映像名稱前加 `--env-file /path/to/original.env`。若啟動時用 `-e` 覆寫過 `IDRAC_IP`、`IDRAC_ID` 或 `IDRAC_PASSWORD`，還原時使用相同的有效設定。原設定已改動時，使用保留的舊設定或直接在原伺服器的 iDRAC Web UI 還原。

Compose 服務請在原服務設定目錄執行下列指令。`run` 讀取目前的 Compose 與環境檔，因此請先確認當中的 iDRAC 位址及帳密與原服務相符。

~~~bash
docker compose stop idrac-fan-control
docker compose run --rm --no-deps -e DRY_RUN=false idrac-fan-control restore
~~~

若 `restore` 失敗，先確認控制器已停止，修復 iDRAC 連線或從實機管理介面處理。Dell 提供依機型和授權而異的原廠散熱設定。 [Dell PowerEdge 散熱設定](https://www.dell.com/support/kbdoc/en-us/000257346/poweredge-how-to-change-the-fan-speed-offset)

`RESTORE_AUTO_ON_EXIT=true` 會在 `auto` 正常退出時嘗試還原。輪詢間隔或讀取溫度時收到停止訊號，控制器可以立即開始還原。若正在寫入風扇設定，會等該指令完成或逾時。Compose 預設允許 `2m` 停機時間。調高 `COMMAND_TIMEOUT` 時，將 `IDRAC_STOP_GRACE_PERIOD` 設為兩倍逾時以上，並留一些清理時間。連線中斷或被強制終止時，遠端還原可能失敗。 [Compose 停機時間](https://docs.docker.com/reference/compose-file/services/#stop_grace_period)

## 調整設定

重新執行 `docker run --rm -it --network host -v "$PWD/config:/config" "$image" setup`，或編輯 `config/.env`。設定選單會以 `600` 權限儲存。若使用 SSH 私鑰，在設定容器和控制器均掛載 `-v "$PWD/secrets:/run/secrets:ro"`，並將設定指向容器內的 `/run/secrets/<檔名>`。參數及其用途列在[設定範例](.env.example)。

若要更換 iDRAC 位址或帳密，先用舊設定停止控制器並確認原伺服器已還原。調整後執行 `validate` 和 `diagnose`。只改了掛載的 `/config/.env` 時，執行 `docker compose restart idrac-fan-control` 或 `docker restart idrac-fan-control`，讓程序重新讀取。若改了 Compose 的 `env_file`、環境變數、映像或掛載，使用 `docker compose up -d` 更新。直接用 `docker run` 傳入這些參數時，需用新的參數重建容器。

### 用設定精靈選擇溫度來源

1. 在要讀取磁碟或本機 GPU 的 Linux Docker 主機，用映像的 `setup` 指令啟動設定選單，選 **Quick setup wizard**。輸入 iDRAC 連線資料，再選感測器來源。可將磁碟、GPU 與 iDRAC 讀值一起納入控制。
2. Linux 磁碟由 `smartctl` 列舉。本機 NVIDIA GPU 由 `nvidia-smi` 列舉。遠端 GPU 可在填入主機及 SSH 資料後，選擇透過 SSH 查詢。以逗號分隔編號選擇多個裝置。掃描未找到裝置時，可以手動輸入路徑或 GPU UUID。
3. 設定偏移量與必要來源。在儲存前核對裝置與曲線。磁碟在精靈和控制器都要加 `--device`，本機 GPU 用 `--gpus all`。Compose 可用 `devices` 或 GPU 覆寫。完成後先執行 `validate` 和 `diagnose`，再依 README 的步驟啟動。

例如 iDRAC 回報 64°C、磁碟回報 55°C、本機 GPU 回報 88°C。若磁碟偏移量為 0°C、GPU 偏移量為 15°C，控制器會用 `max(64, 55, 88 − 15) = 73°C`。使用預設線性曲線時，73°C 位於 70°C 的 40% 和 75°C 的 50% 之間，因此命令風扇以 **46%** 占空比運作。 [來源設定、裝置存取與保護規則](docs/TEMPERATURE_SOURCES.md#choose-devices-with-the-setup-wizard)

### 決定哪些溫度來源必須可用

`TEMPERATURE_SOURCES` 支援 `idrac`、`esxi`、`linux_disk`、`gpu`、`remote_gpu`。如果磁碟和 iDRAC 溫度都要納入控制，可以設定：

~~~dotenv
TEMPERATURE_SOURCES=idrac,linux_disk
REQUIRED_TEMPERATURE_SOURCES=idrac,linux_disk
LINUX_DISK_DEVICES=/dev/nvme1
FAILSAFE_ON_ERROR=true
FAILSAFE_FAN_SPEED=70
~~~

在 Compose 的 `devices` 掛載 `/dev/nvme1:/dev/nvme1`。必要來源的清單須為已啟用來源的子集，每個必要來源至少要有一筆有效讀值。例如 `linux_disk` 包含三顆磁碟時，其中任一顆有效就滿足此條件。留空沿用舊設定只要有一個有效來源就繼續計算的行為。當必要來源失聯，或所有讀值都無效時，啟用的 fail-safe 會依 `FAILSAFE_FAN_SPEED` 運作。該速度須大於或等於 `FAN_SPEED_CRITICAL`。若關閉 fail-safe，該輪會記錄錯誤並保留已套用的風扇設定。 [磁碟、ESXi 與遠端 GPU 設定](docs/TEMPERATURE_SOURCES.md)

### 讀取本機 NVIDIA GPU

主機須有 NVIDIA 驅動和 Container Toolkit。把 `gpu` 加入 `TEMPERATURE_SOURCES`，並在所有 Compose 命令使用同一組檔案。

~~~bash
docker compose -f docker-compose.yml -f docker-compose.gpu.yml run --rm idrac-fan-control diagnose
docker compose -f docker-compose.yml -f docker-compose.gpu.yml up -d
~~~

遠端 `remote_gpu` 由 SSH 讀取 VM 上的 `nvidia-smi`，控制器主機只需管理網路和 SSH 憑證。 [Docker GPU 支援](https://docs.docker.com/compose/how-tos/gpu-support/)

### 調整風扇曲線

控制器以套用各來源溫度偏移量後的最大值決定轉速。來源回報的原始值須介於 −20°C 和 150°C。GPU 預設扣除 15°C，可依散熱需求調整。

| 溫度門檻 | 轉速設定 | 預設值 |
| --- | --- | --- |
| 低於 `TEMP_LOW` | `FAN_SPEED_IDLE` | 30% |
| `TEMP_LOW=65` | `FAN_SPEED_LOW` | 30% |
| `TEMP_MEDIUM=70` | `FAN_SPEED_MEDIUM` | 40% |
| `TEMP_HIGH=75` | `FAN_SPEED_HIGH` | 50% |
| `TEMP_CRITICAL=80` | `FAN_SPEED_CRITICAL` | 60% |

`FAN_SPEED_INTERPOLATION=true` 時，四個溫度門檻之間以線性插值計算並向上取整。低於最低門檻固定使用 idle，達到最高門檻後固定用 critical。上述預設曲線在 73°C 時為 46%。設成 `false` 後為階梯模式，升檔立即生效，降到上一檔門檻減去 `HYSTERESIS` 時才降檔。

## 升級與回復

1. 備份 `config/.env` 或原有的 Compose `.env`，並記錄既有容器的映像 ID 與 digest。映像是本機建置而沒有 registry digest 時，可以用映像 ID 還原，只要該映像仍留在主機上。

   ~~~bash
   image_id="$(docker inspect --format '{{.Image}}' idrac-fan-control)"
   docker image inspect --format '{{println .Id}}{{range .RepoDigests}}{{println .}}{{end}}' "$image_id"
   ~~~

2. 從 GitHub Container Registry 拉取新映像。原有 Compose 服務可沿用環境檔、日誌和裝置掛載。使用支援 `IDRAC_FAN_CONTROL_IMAGE` 的 Compose 範本時設定此變數，其他範本修改服務 `image:`。 [映像版本](https://github.com/DF-wu/iDRACFanSpeedControl/pkgs/container/idrac-fan-control)
3. 用新映像執行 `validate`、`diagnose`。停止舊服務並確認風扇已交還 Dell，再以新映像啟動控制器。Compose 執行 `docker compose up -d`。直接使用 Docker 時，先移除已停止的舊容器，再用原有掛載與參數執行 `docker run`。
4. 回復時先停掉新版並還原 Dell 自動控制。改回原本的映像與設定。若該映像支援 `validate` 和 `diagnose`，先執行這兩項檢查再啟動。回復到 v2.0.1 時，先從 iDRAC Web UI 確認可讀取感測器，再依原有部署方式啟動並監看。v2.0.1 依 `OPERATION_MODE` 決定行為，傳入 `diagnose` 也可能立即套用風扇設定。

長時間運行時，請用主機的日誌輪替機制管理 `logs/fan_control.log` 容量。

## 開發時驗證

~~~bash
make test-container
~~~

這個目標會建置本機映像，並在無網路的容器執行模擬測試。可用 `make docker-build` 只建置映像，再為所有 Compose 操作設定 `IDRAC_FAN_CONTROL_IMAGE=idrac-fan-control:local`。硬體、網路及韌體相容性仍須針對實機檢查。
