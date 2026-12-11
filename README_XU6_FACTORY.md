# XU6 工廠預燒說明（STM32G474）

本檔是 XU6 專案給工廠的預燒測試韌體。目標晶片是 **STM32G474**。它只用來確認燒錄流程，不是產品功能韌體。零件上到 PCBA 之後，必須再燒錄正式產品韌體，本檔會被覆蓋。

## 為什麼使用這份 bin

客戶與廠商都沒有提供 XU6 的正式預燒 bin。為了先把工廠的燒錄、讀回與開機確認跑通，這裡用自行建置的測試韌體代替。

這是權宜做法，範圍只有：

- 燒錄器能不能把映像寫進 STM32G474 的 Flash
- 讀回的內容是否與提供的 bin 一致
- 晶片重置後是否從 `0x08000000` 開機
- 若治具有接 UART，是否印出含 `xu6` 的晶片識別紀錄

它不測試馬達、電源或產品功能，也不能取代客戶或原廠日後提供的正式預燒檔。正式檔一旦提供，工廠應改用正式檔，並停止使用本測試 bin。

## 檔案

| 檔案 | 用途 |
| --- | --- |
| `build/xu6.bin` | 交給工廠的燒錄檔。原始二進位，長度 1804 bytes |
| `build/xu6_flash_dump.bin` | 從驗證板讀回的內容，與 `build/xu6.bin` 逐 byte 相同 |

兩份檔案內容一樣。工廠燒錄請使用 `build/xu6.bin`。燒錄位址固定為 **`0x08000000`**。這個 bin 本身沒有位址紀錄，工具若預設燒到別的位址，晶片不會從這份測試韌體開機。

## bin 如何產生

1. 韌體原始碼在本專案：
   - `src/startup.c`：中斷向量與啟動程式。向量表放在 Flash 開頭。
   - `src/main.c`：讀取晶片識別與 Flash 大小，並從 USART1 輸出報告。
   - `linker/stm32g4.ld`：程式放在 `0x08000000`，堆疊放在 `0x20008000`。
2. 使用 `arm-none-eabi-gcc`（Cortex-M4、Thumb、soft-float）建置：

   ```bash
   make
   ```

   產物是 `build/xu6.elf` 與 `build/xu6.bin`。
3. 當時沒有 STM32G474 開發板可做燒錄確認。驗證是在 EVSPIN32G4 上完成。該板的 STSPIN32G4 內部是 STM32G431（DEV_ID `0x468`），不是 STM32G474。驗證步驟是 `scripts/xu6_preburn.sh`：燒錄 `build/xu6.bin`、讀回成 `build/xu6_flash_dump.bin`、比對一致、重置後從 ST-LINK 虛擬序列埠看到 `xu6` 與 `PREBURN_RESULT: PASS`。

因此，這份 bin 是原始碼直接編譯出來的，不是從 STM32G431 裡抽出的專用映像。STM32G474 與 STM32G431 都是 Cortex-M4，開機位址同為 `0x08000000`，這份映像只使用兩邊都有的時脈、GPIO、USART1 與識別暫存器，所以可以寫入 STM32G474 做預燒流程測試。

## 工廠燒錄方式

1. 確認零件是 STM32G474，燒錄器演算法選 STM32G474，不要沿用 STM32G431 的設定。
2. 將 `build/xu6.bin` 燒入 **`0x08000000`**。
3. 只擦除並寫入這份映像所佔的範圍。STM32G474 的 Flash 頁大小是 2 KB，實際會動到開頭那一頁。
4. 讀回 `0x08000000` 起的 1804 bytes，與 `build/xu6.bin` 比對，必須完全相同。
5. 不要寫 Option Bytes。不要開啟讀出保護（RDP）。不要改 boot 設定。
6. 重置晶片。系統 bootloader 在 ROM，不受這次使用者 Flash 寫入影響。
7. 零件上到 PCBA 後，改燒正式產品韌體。正式韌體會覆蓋 `0x08000000` 的這份測試映像。

這次燒錄只消耗一次 Flash 擦寫，不會鎖死晶片，也不會讓後續正式韌體無法燒錄。預燒請在零件焊上 PCBA 之前進行。

## 在 STM32G474 上預期看到的紀錄

韌體從復位後的內部 16 MHz 時脈執行，約每 0.8 秒從 **USART1 TX（PA9）** 送出一次報告。格式是 115200、8N1。治具必須接收 PA9，才看得到下列文字。只做燒錄與讀回比對時，可以不接 UART。

STM32G474 的 DEV_ID 是 `0x469`。同一份韌體在 G474 上會印出：

```text
PROJECT: xu6
CHIP_DETAIL: STM32G471/STM32G473/STM32G474/STM32G483/STM32G484
IS_STM32G474: FAMILY
FLASH_SIZE_KB: <該顆晶片暫存器讀到的 KB 數>
SRAM_SIZE_KB: 128
PREBURN_RESULT: PASS
==== XU6 PRODUCTION PREBURN PASS ====
```

`IS_STM32G474: FAMILY` 表示 IDCODE 屬於 G474 所在的系列（G471 / G473 / G474 / G483 / G484）。硬體暫存器無法再把 G474 和其他四個料號分開。`FLASH_SIZE_KB` 是這顆晶片的實際 Flash 大小。`PREBURN_RESULT: PASS` 表示讀到已知的 STM32G4，且 Flash 大小在 16 KB 到 2048 KB 之間。

日誌裡必須有小寫的 `xu6`。

在 EVSPIN32G4 上的實測結果與此不同，因為該板是 STM32G431：`DEV_ID` 為 `0x0468`，`IS_STM32G474` 為 `NO`，Flash 為 128 KB，SRAM 為 32 KB，`PREBURN_RESULT` 仍為 `PASS`。工廠不要把 EVK 上的這組數值當成 STM32G474 的合格標準。

## 注意事項

- PA9 會被設成 UART 輸出。預燒治具若把 PA9 接到電源或其他強驅動信號，執行這份韌體時腳位會互搶。只做離線燒錄與讀回，不讓晶片執行，就不會驅動 PA9。
- SRAM 大小是依 DEV_ID 對照系列資料，不是從暫存器讀出。Flash 大小才是晶片暫存器的讀值。
- 本檔不能當作產品出貨韌體。PCBA 燒錄必須使用正式產品韌體。
