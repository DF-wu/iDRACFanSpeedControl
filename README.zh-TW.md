# iDRAC Fan Speed Control

[English](README.md) · **繁體中文** · [容器映像](https://github.com/DF-wu/iDRACFanSpeedControl/pkgs/container/idrac-fan-control)

依溫度曲線調整 Dell PowerEdge 的風扇。除了 iDRAC 感測器，也可讀取 ESXi NVMe、Linux 磁碟 SMART，以及本機或遠端 NVIDIA GPU。程式會用套用各來源偏移量後的最高有效溫度決定轉速。

## 試玩終端機儀表板

在終端機切到專案目錄，執行下方指令即可試玩。Demo 使用模擬資料，無需接硬體或設定帳密。

~~~bash
make monitor-demo
~~~

按 `d` 切換負載、`f` 模擬感測器失聯，空白鍵暫停或繼續，`q` 離開。

服務開始寫日誌後，執行 `make monitor`，或在 `make tui` 選 **Live dashboard**，即可從週期日誌唯讀查看最新狀態與近期趨勢。 [儀表板使用說明](USAGE_GUIDE.md#即時儀表板)

## 安裝前

- 準備有 Compose 外掛（`docker compose`）的 Docker 主機，並確認能透過 UDP 623 連到 iDRAC。使用 Docker Apps 的 TrueNAS SCALE 可從 [Apps → Install via YAML](docs/TRUENAS.md) 安裝。
- 在 iDRAC 啟用 **IPMI over LAN**，並使用有權下達 IPMI 風扇指令的帳號。請將 iDRAC 留在私有管理網路。 [Dell iDRAC8 IPMI 設定](https://www.dell.com/support/manuals/en-us/dell-idrac-service-module-2.0/idrac8_ug_pub-v1/ipmi-settings?guid=guid-6e42f563-a981-47b9-8d5a-7f0f9d52c2ef&lang=en-us)
- 維護者實測的機型是 PowerEdge R730xd 搭配 iDRAC 8。OEM 風扇指令的支援情況因 iDRAC 世代和韌體而異。依社群實測，iDRAC 9 自韌體 3.34.34.34 起會拒絕這組指令。 [社群相容性紀錄](https://github.com/tigerblue77/Dell_iDRAC_fan_controller_Docker#requirements)

## 用 iDRAC 感測器快速開始

1. 下載專案並建立僅限自己讀寫的設定檔。

   ~~~bash
   git clone https://github.com/DF-wu/iDRACFanSpeedControl.git
   cd iDRACFanSpeedControl
   install -m 600 .env.example .env
   ~~~

   編輯 `.env`，填入你自己的 `IDRAC_IP`、`IDRAC_ID`、`IDRAC_PASSWORD`。先使用 `TEMPERATURE_SOURCES=idrac`、`OPERATION_MODE=auto`、`DRY_RUN=false` 和 `RESTORE_AUTO_ON_EXIT=true`。若密碼含有 `$`，請用單引號包住。 [Compose 環境檔語法](https://docs.docker.com/compose/how-tos/environment-variables/variable-interpolation/#env-file-syntax)

2. 下載映像，檢查連線與溫度來源。

   ~~~bash
   docker compose pull
   docker compose run --rm idrac-fan-control diagnose
   ~~~

   確認 iDRAC/IPMI、iDRAC 溫度來源和轉速預覽均顯示 `PASS`。`diagnose` 會讀取溫度並預覽轉速，全程不寫入風扇設定。讀取成功後，還要 分別實測 OEM 寫入與還原。

3. 選擇可在旁監看的維護時段，保持 iDRAC Web UI 開啟。短暫設定全速、觀察風扇 RPM，再確認能交還 Dell 自動控制。即使測試指令失敗，也要執行 `restore`。

   ~~~bash
   docker compose run --rm idrac-fan-control manual 100
   docker compose run --rm idrac-fan-control restore
   ~~~

   若指令失敗或硬體反應不符預期，請先排除問題。正式長時間運行前，請在實際負載下觀察溫度，並依機器的散熱需求調整曲線。

4. 啟動服務並觀察溫度與轉速。

   ~~~bash
   docker compose up -d
   docker compose logs -f idrac-fan-control
   ~~~

   按 Ctrl+C 可離開日誌畫面，服務會繼續在背景執行。

## 停止並交還 Dell 自動控制

先停止服務，避免還原後又被下一輪控制覆寫。最後在 iDRAC Web UI 確認 Dell 自動控制與溫度。

~~~bash
docker compose stop idrac-fan-control
docker compose run --rm idrac-fan-control restore
~~~

啟用 `RESTORE_AUTO_ON_EXIT=true` 時，正常停止也會嘗試還原。網路中斷或容器被強制終止都可能讓還原指令無法送達。`manual` 和 `once` 會保留已套用的轉速，直到你執行 `restore`。若溫度已經異常，請立即從 iDRAC 或實體主控台確認機器狀態。 [維運與復原](USAGE_GUIDE.md)

## 用設定精靈選磁碟和 GPU

執行 `make tui`，選 **Quick setup wizard**。先選溫度來源，再從清單勾選要監控的 SMART 磁碟和 NVIDIA GPU。儲存前會顯示選取的裝置、溫度如何決定轉速，以及哪些來源失聯時會觸發保護轉速。 [設定精靈與計算範例](USAGE_GUIDE.md#用設定精靈選擇溫度來源)

## 接下來

- 溫度來源、必要來源與其他參數列在[設定範例](.env.example)。
- [維運與升級](USAGE_GUIDE.md)涵蓋 GPU 設定、映像版本固定、風扇曲線與常用命令。[故障排除](docs/TROUBLESHOOTING.md)列出常見錯誤與診斷方式。
- 執行 `make test-container` 在 Docker 內用模擬資料驗證程式變更。 [控制器設計與研究](docs/DESIGN.md)

[MIT 授權](LICENSE)
