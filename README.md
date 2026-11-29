# TinyFPGA BX — Random String Generator

適用於 **TinyFPGA BX（Lattice iCE40LP8K-CM81）** 的 Verilog FPGA 專案：板載 Boot LED 慢速閃爍，並且每 **15 秒** 自動產生一筆 **256 bytes**、僅包含大寫英文字母（`A-Z`）與阿拉伯數字（`0-9`）的亂數字串，同步輸出至原生 USB 虛擬序列埠與硬體 UART 腳位。

## 功能特色

- **Boot LED 慢速閃爍**：板載 `LED`（腳位 `B3`）以 **0.5 Hz**（亮 1 秒、滅 1 秒）慢速閃爍，作為系統運作指示。
- **均勻無偏差 256-byte 亂數字串**：
  - 使用 48 MHz 持續運轉的 32-bit xorshift PRNG（週期 $2^{32}-1$）。
  - 透過拒絕採樣（`< 36`）均勻映射至 `'0'..'9'` 與 `'A'..'Z'`（共 36 字元，無模數偏差）。
  - 寫入 256-byte BRAM 後連續零停頓串流發送，預設尾端附加 `\r\n` 換行（可在 `rtl/top.v` 將 `.APPEND_CRLF(1)` 改為 `0` 以輸出純 256 bytes）。
- **雙序列埠獨立輸出**（不互相阻塞）：
  1. **原生 USB 虛擬序列埠（USB CDC ACM）**：透過 TinyFPGA BX 本身的 Micro-USB 連接線輸出（VID `1D50` / PID `6130`，使用 `usb/` 軟核，Windows 內建 `usbser.sys` 免驅動）。
  2. **硬體 3.3V TTL UART TX**：同時於板子絲印 **`1`**（`PIN_1` / FPGA 腳位 `A2`）以 **115200 baud、8N1** 輸出；即使中斷 USB 改採外部電源／行動電源獨立供電，仍會每 15 秒正常輸出，不會被 USB 狀態卡住。

## 專案結構

```text
TinyFPGA_RandomStringGenerator/
├── apio.ini                 # Apio 專案設定（tinyfpga-bx、48 MHz 時序最佳化）
├── pins.pcf                 # TinyFPGA BX 腳位約束檔
├── requirements.txt         # Python 相依套件（apio、tinyprog、pyserial）
├── rtl/
│   ├── top.v                # 頂層模組（48 MHz PLL、1s LED 閃爍、15s 觸發、雙埠串流）
│   ├── pll.v                # 16 MHz → 48 MHz SB_PLL40_CORE 設定
│   ├── rand_str_gen.v       # 32-bit xorshift PRNG + 無偏差 [0-9A-Z] 產生器
│   ├── buf_tx.v             # 256-byte BRAM 緩衝串流傳送模組
│   └── uart_tx.v            # 115200-8N1 硬體 UART TX 模組
├── usb/                     # iCE40 全速 USB CDC 序列埠軟核（Apache-2.0，附 LICENSE）
├── tb/
│   └── rand_str_tb.v        # Icarus Verilog 單元測試檔
└── scripts/
    ├── monitor_serial.py    # 序列埠即時監看工具
    ├── verify_uart.py       # 自動驗證 256 bytes / [0-9A-Z] / 15 秒間隔與字元分佈
    └── run_sim.py           # 跨平台 Icarus Verilog 單元模擬腳本
```

## 開發環境安裝

```powershell
pip install -r requirements.txt
apio packages install
```

> **Windows + Yosys 0.63 注意事項**：若遇到 `std::system_error: Invalid argument`，請設定環境變數 `YOSYS_MAX_THREADS=1`（PowerShell：`$env:YOSYS_MAX_THREADS = "1"` 或寫入使用者環境變數）。

## 編譯、模擬與燒錄

### 1. 執行單元模擬

```powershell
python scripts\run_sim.py
```

### 2. 編譯 Bitstream

```powershell
apio build
```

（參考資源使用：`1265 / 7680` LC（16%）、`4 / 32` BRAM（12%）、`1 / 2` PLL，`clk_48mhz` 最高頻率 ~53 MHz PASS。）

### 3. 燒錄到 TinyFPGA BX

1. 先按一下開發板上的實體 **Reset 按鈕**，確認 Boot LED 呈呼吸燈（Bootloader 模式）。
2. 執行：

```powershell
apio upload
```

> **重新插拔 USB 說明**：TinyFPGA BX Bootloader（`bver 1.0.1`）插在電腦 USB 上時會刻意停留在 Bootloader 模式等待 `tinyprog`。不需重燒，直接執行 `tinyprog -b` 即可跳轉執行 Flash 中的使用者程式；若接在純供電（外部電源供應器或行動電源），上電約 1 秒後即會自動啟動。

## 讀取與驗證輸出

### 方式一：透過板子本身 Micro-USB（自動偵測 `1D50:6130`）

```powershell
python scripts\monitor_serial.py
```

### 方式二：透過硬體 UART（外部供電＋USB-TTL 轉接器）

- **接線**：TinyFPGA BX 絲印 **`1`（`PIN_1` / `A2`）** → USB-TTL **`RX`**、`GND` → `GND`（3.3V TTL）
- **參數**：`115200` baud、8N1

```powershell
# 即時監看（以 COM23 為例）
python scripts\monitor_serial.py -p COM23

# 自動驗證連續兩筆（長度 256 bytes、[0-9A-Z]、間隔 15 秒、分佈統計）
python scripts\verify_uart.py -p COM23
```

## 授權

- 本專案採用 **GNU General Public License v3.0 (GPL-3.0)** 授權，詳見根目錄 [LICENSE](LICENSE)。
- `usb/` 目錄下之 USB CDC 軟核改編自 [davidthings/tinyfpga_bx_usbserial](https://github.com/davidthings/tinyfpga_bx_usbserial)（Apache License 2.0，與 GPL-3.0 相容，原授權與聲明保留於 [usb/LICENSE](usb/LICENSE)）。
