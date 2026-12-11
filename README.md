# xu6 產線預燒測試（EVSPIN32G4）

這份韌體燒進 EVSPIN32G4 上的 STSPIN32G4，從晶片內部的識別暫存器讀出型號與 Flash 大小，再從板載 ST-LINK/V2.1 的虛擬序列埠印出專案 `xu6` 的預燒報告。`scripts/xu6_preburn.sh` 會完成建置、燒錄、把 Flash 讀回成 bin、重置開發板，並檢查 ST-LINK console 裡有沒有 `xu6` 與晶片資訊。

## 這台機器上看到的 ST-LINK

`lsusb` 目前列舉為：

```text
Bus 003 Device 033: ID 0483:374b STMicroelectronics ST-LINK/V2.1
```

`0483:374b` 是 ST-LINK/V2.1。匯流排與裝置編號會隨插拔改變，腳本以這個 USB ID 為準，並在編號剛好是 Bus 003 Device 033 時另外標明。

虛擬序列埠（ST-LINK console）是：

```text
/dev/serial/by-id/usb-STMicroelectronics_STM32_STLink_*-if02
```

在這台機器上它目前對應 `/dev/ttyACM1`。韌體使用 USART1：PA9 為 TX、PA10 為 RX、115200 8N1。這是 UM2850 第 5.3 節寫的接法，虛擬 COM 接到 STSPIN32G4 的 PA9/PA10，不是 Nucleo 常用的 USART2 PA2/PA3。

## 韌體印出的內容

開機後約 50 ms，之後大約每 0.8 秒重複一次。時脈停在復位後的 HSI 16 MHz，沒有切 PLL。

| 欄位 | 來源 |
| --- | --- |
| `DEV_ID` / `REV_ID` | `DBGMCU_IDCODE`（`0xE0042000`） |
| `FLASH_SIZE_KB` | Flash size 暫存器（`0x1FFF75E0`），單位是 KB |
| `SRAM_SIZE_KB` / `CCM_SIZE_KB` | 依 DEV_ID 對照系列資料，STM32G4 沒有 SRAM 大小暫存器 |
| `PACKAGE` | Package data（`0x1FFF7500`） |
| `UID` | 96-bit unique ID（`0x1FFF7590`） |
| `CPUID` | Cortex-M CPUID（`0xE000ED00`） |

DEV_ID 對照：

| DEV_ID | 晶片 | `IS_STM32G474` | SRAM |
| --- | --- | --- | --- |
| `0x468` | STM32G431 / STM32G441 | `NO` | 32 KB，CCM 10 KB |
| `0x469` | STM32G471 / G473 / G474 / G483 / G484 | `FAMILY` | 128 KB，CCM 32 KB |
| `0x479` | STM32G491 / STM32G4A1 | `NO` | 112 KB |

`0x469` 的 IDCODE 涵蓋 STM32G474，但不能把它和其他 G47x/G48x 分開，所以結果寫 `FAMILY`，不寫成已確認就是 G474。

EVSPIN32G4 上的 STSPIN32G4 內部是 STM32G431（128 KB Flash、32 KB SRAM）。這塊板的預期讀值是 `IS_STM32G474: NO`、`FLASH_SIZE_KB: 128`、`SRAM_SIZE_KB: 32`。預燒結果 `PASS` 表示讀到已知的 STM32G4 DEV_ID，而且 Flash 大小落在 16 KB 到 2048 KB。它不是「必須是 G474 才算通過」。

報告裡一定有小寫的 `xu6`，這一行是：

```text
PROJECT: xu6
```

結尾是：

```text
PREBURN_RESULT: PASS
==== XU6 PRODUCTION PREBURN PASS ====
```

識別失敗時，同樣的位置會是 `FAIL`。

## 如何執行

需要：

- `arm-none-eabi-gcc`（這台機器放在 `~/.local/toolchains/xpack-arm-none-eabi-gcc-*/bin`）
- `st-flash` 與 `st-info`（這台機器是裝在 `~/.local/bin` 的 stlink 1.8.0，程式庫在 `~/.local/lib`）
- Python 3 的 `pyserial`
- 使用者在 `dialout` 群組，才能開虛擬序列埠

```bash
./scripts/xu6_preburn.sh
```

腳本順序：

1. 用 `lsusb` 確認 `0483:374b`。
2. 建置 `build/xu6.elf` 與 `build/xu6.bin`。
3. 若 ST-LINK 虛擬磁碟已掛載，先卸除，否則無法從大容量模式切到 SWD。
4. `st-info --probe`。若 USB 節點是 `root:root` 而 libusb 不能寫入，且本機已有 `ubuntu:24.04` 映像，腳本會改用 Docker 執行 `st-flash` / `st-info`。
5. 燒錄到 `0x08000000`。
6. 把剛寫入的範圍讀回 `build/xu6_flash_dump.bin`，並與 `build/xu6.bin` 比對。
7. 重置開發板。
8. 從 ST-LINK console 收日誌到 `build/stlink_console.log`。
9. 檢查日誌裡有沒有 `xu6`、晶片名稱、Flash / SRAM 大小，並寫入 `build/preburn_report.txt`。

離開碼：`0` 表示預燒 PASS 且日誌有 `xu6`；`2` 表示 ST-LINK 或 SWD 連不上；`3` 表示日誌沒有 `xu6`；`4` 表示報告不完整；`5` 表示有報告但結果不是 PASS。

只建置、不燒錄：

```bash
make
```

## 這次在這台筆電上的結果

ST-LINK 本身有回應（韌體 V2J47S34，序號 `066BFF544857787187082138`），虛擬磁碟標籤是 `EVSPIN32G4`。磁碟上的 `FAIL.TXT` 寫著：

```text
The interface firmware FAILED to reset/halt the target MCU
```

SWD 進入失敗（`ENTER_SWD error (0x09)`）。`./scripts/xu6_preburn.sh` 這次量到的目標電壓是 **4 mV**。USB 只把板載 ST-LINK（STM32F103）供電起來；STSPIN32G4 的 VDD 來自板子自己的電源，UM2850 要求從 CON2 供 10 V 到 75 V，LED1 亮才表示功率電源存在。MCU 沒有 3.3 V 時，無法燒錄、無法讀回 bin，ST-LINK console 也不會出現 `xu6`。

CON2 是馬達功率輸入，最高 75 V，而且這塊板的 USB 與功率級沒有隔離。接電源、量測與燒錄請照 UM2850 的安全規定，由熟悉該板的人操作。MCU 上電之後再執行 `./scripts/xu6_preburn.sh`，腳本就會燒錄、讀回並檢查 console。
