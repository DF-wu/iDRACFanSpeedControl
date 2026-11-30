# iDRAC Fan Speed Control

[English](README.md) · **繁體中文** · [公開容器映像](https://github.com/DF-wu/iDRACFanSpeedControl/pkgs/container/idrac-fan-control)

依據 iDRAC 感測器、ESXi NVMe SMART、Linux 磁碟或 NVIDIA GPU 的溫度來控制 Dell PowerEdge 風扇。設定、診斷、監看和持續控制都使用同一個映像。

## 用 Docker 快速開始

準備能透過 UDP 623 連到 iDRAC 的 Linux Docker 主機。在 iDRAC 啟用 **IPMI over LAN**，使用具有風扇控制權限的帳號。維護者實測 PowerEdge R730xd 搭配 iDRAC 8。OEM 風扇指令因機型和韌體而異，社群實測 iDRAC 9 自韌體 3.34.34.34 起會拒絕這組指令。 [Dell iDRAC8 IPMI 設定](https://www.dell.com/support/manuals/en-us/dell-idrac-service-module-2.0/idrac8_ug_pub-v1/ipmi-settings?guid=guid-6e42f563-a981-47b9-8d5a-7f0f9d52c2ef&lang=en-us) · [社群相容性紀錄](https://github.com/tigerblue77/Dell_iDRAC_fan_controller_Docker#requirements)

1. **下載映像並開啟精靈。** 在準備儲存設定與日誌的目錄執行下方指令。若要試用本儲存庫的 PR 預覽映像，請使用對應的 `pr-<編號>` 標籤。

   ~~~bash
   image=ghcr.io/df-wu/idrac-fan-control:latest
   docker pull "$image"
   mkdir -p -m 700 config logs
   docker run --rm -it --network host \
     -v "$PWD/config:/config" "$image" setup
   ~~~

   選 **Quick setup wizard**，填入 iDRAC 資料，選 **iDRAC sensors only** 並儲存。精靈會以 `600` 權限寫入 `config/.env`，請妥善保存。要監控磁碟或 GPU，啟動精靈時也要提供所需的裝置。 [裝置探索與掛載](docs/TEMPERATURE_SOURCES.md#discovery-and-runtime-access)

2. **檢查連線與溫度。** 確認 iDRAC 連線、啟用的溫度來源和轉速預覽皆顯示 `PASS`。

   ~~~bash
   docker run --rm --network host -v "$PWD/config:/config:ro" "$image" diagnose
   ~~~

3. **實測手動控制與還原。** 在有人監看的維護時段保持 iDRAC Web UI 開啟，短暫設為全速並觀察風扇 RPM。即使測試指令失敗也要執行 `restore`，並在 iDRAC 確認已交回 Dell 自動控制。

   ~~~bash
   docker run --rm --network host -v "$PWD/config:/config:ro" "$image" manual 100
   docker run --rm --network host -v "$PWD/config:/config:ro" "$image" restore
   ~~~

4. **啟動控制器。** 先確認第一筆風扇決策，在實際負載下觀察溫度，再讓服務無人值守。

   ~~~bash
   docker run -d --name idrac-fan-control --restart unless-stopped \
     --stop-timeout 120 --network host \
     -v "$PWD/config:/config:ro" -v "$PWD/logs:/var/log/fan-control" \
     "$image" auto
   docker logs -f idrac-fan-control
   ~~~

   按 Ctrl+C 可離開日誌畫面。

## 監看或停止控制器

在同一目錄開啟即時儀表板。要用模擬資料試玩，可執行 `docker run --rm -it "$image" monitor --demo`。

~~~bash
docker run --rm -it -v "$PWD/config:/config:ro" \
  -v "$PWD/logs:/var/log/fan-control:ro" "$image" monitor
~~~

先停止服務，再交還 Dell 自動控制。完成後在 iDRAC 確認風扇模式與實際溫度。

~~~bash
docker stop idrac-fan-control
docker run --rm --network host -v "$PWD/config:/config:ro" "$image" restore
~~~

## 部署與維運

- 在 TrueNAS SCALE 用 dataset 保存設定與日誌，從 Apps 安裝。 [TrueNAS 指南](docs/TRUENAS.md)
- 既有 Compose 服務可沿用環境檔與掛載來升級映像。 [升級與回復](USAGE_GUIDE.md#升級與回復)
- 選擇磁碟與 GPU，設定溫度偏移量，了解風扇占空比如何計算。 [設定精靈](USAGE_GUIDE.md#用設定精靈選擇溫度來源)
- 查看即時監控與診斷方法。 [儀表板說明](USAGE_GUIDE.md#即時儀表板) · [故障排除](docs/TROUBLESHOOTING.md)

[MIT 授權](LICENSE)
