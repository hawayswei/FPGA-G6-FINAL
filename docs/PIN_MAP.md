# PYNQ-Z2 腳位總表（Pin map）

最後更新：2026-11-30。新增或改腳位時，先改這份表，再改 XDC。
實際怎麼插線（每個元件逐腳、線色、麵包板）見 [`WIRING.md`](WIRING.md)。
來源：`constr/*.xdc`、`hw_tests/*/constr/*.xdc`、課程 `PYNQ-Z2 v1.0.xdc`。

## 1. 已使用

| 介面 | 元件 | 訊號 → FPGA 腳 | 電源 | 狀態 |
|---|---|---|---|---|
| 板上 | 按鈕 btn0–3 | D19, D20, L20, L19 | — | 主專案 |
| 板上 | 開關 sw0–1 | M20, M19 | — | 主專案 |
| 板上 | LED0–3 | R14, P14, N16, M14 | — | 主專案 |
| 板上 | RGB LD4 r/g/b | N15, G17, L15 | — | 主專案 |
| 板上 | RGB LD5 r/g/b | M15, L14, G14 | — | 主專案用 r（蜂鳴器 SIG 鏡像，2026-12-07 起）與 b；OLED 測試用全部 |
| Pmod A 上排 pin 1–4 | ~~PmodACL2 (SPI)~~ | cs_n Y18, mosi Y19, miso Y16, sclk Y17 | Pmod pin 5/6 (3.3 V) | **2026-11-30 決定由 GY-521 取代**；2026-12-02 已整合，`acl2.xdc` 已刪除，這 4 腳已釋出 |
| Pmod A 下排 pin 9–10 | 藍牙模組 UART | tx W18, rx W19 (PULLUP) | Pmod pin 11/12 (3.3 V) | 主專案 `bt.xdc` |
| Pmod B 上排 pin 3–4 | Pmod TMP3 (I2C 0x48) | scl T11, sda T10 (PULLUP) | Pmod pin 5/6 (3.3 V) | 主專案 `tmp3.xdc` |
| Arduino 數位 AR8–AR13 | 1602A LCD (4-bit) | RS V17, E V18, D4 T16, D5 R17, D6 P18, D7 N17 | **5 V**；RW 接 GND；V0 串 5.6 kΩ 到 GND | `hw_tests/lcd1602`，已實測；2026-12-02 起主專案 `constr/lcd_buzzer.xdc` |
| Arduino `SCL` / `SDA` | 0.96" OLED (I2C 0x3C) | scl **P15**, sda **P16** | **3.3 V** | `hw_tests/ssd1306_oled`，已實測 |

注意：課程 XDC 寫 `ar_scl = P16`、`ar_sda = P15`，OLED 實測要對調才會動（SCL = P15、SDA = P16）。
尚未對照電路圖確認原因，**以實測為準**。

## 2. 規劃中（2026-11-30）

| 元件 | 接到 | FPGA 腳 | 電源 | 備註 |
|---|---|---|---|---|
| GY-521 (MPU-6050, I2C 0x68) | Arduino `SCL` / `SDA`（與 OLED 共用匯流排） | scl P15, sda P16 | **3.3 V** | **主專案的加速度計（取代 ACL2）**；位址 0x68 與 OLED 0x3C 不衝突；XDA、XCL 不接；AD0 不接（= 0x68） |
| GY-521 INT（選用） | AR7 | U17 | — | 先不接，保留 |
| Seeed Grove Buzzer v1.3 (GND VCC NC SIG) | AR4 | V15 | 先 3.3 V | 用 Grove 轉杜邦線（黑 GND、紅 VCC、白 NC、黃 SIG）；SIG 經 R1 推電晶體 Q1；NC 不接。2026-12-02 起主專案 `constr/lcd_buzzer.xdc` |

## 3. 尚未使用（可再分配）

| 位置 | FPGA 腳 |
|---|---|
| Arduino AR0, AR1, AR3, AR5, AR6 | T14, U12, V13, T15, R16 |
| Arduino AR2 | U13（PUDC_B 腳，設定期間狀態特殊，**不要接會發聲／會動的元件**） |
| Arduino A0–A5（當數位腳用） | Y11, Y12, W11, V11, T5, U10 |
| Arduino ICSP SPI | miso W15, mosi T12, sck H15, ss F16 |
| Pmod A 下排 pin 7–8 | U18, U19 |
| Pmod B 上排 pin 1–2 | W14, Y14 |
| Pmod B 下排 pin 7–10 | V16, W16, V12, W13 |

## 4. 電源分配規則

- 所有 FPGA 腳位都是 3.3 V，**不可以讓任何訊號線出現 5 V**。
- 麵包板兩側電源軌分開用，並在麵包板上貼標籤：
  - 左側 + 軌 = **5 V**（只給 1602A LCD 的 VDD、背光 A）
  - 右側 + 軌 = **3.3 V**（GY-521、OLED、蜂鳴器）
  - 兩側 − 軌都接 GND，並用一條線把兩條 − 軌連起來
- Pmod 元件（ACL2、藍牙、TMP3）用 Pmod 自己的 VCC/GND 腳，不經過麵包板。
- OLED 的上拉電阻接在它自己的 VCC 上，**OLED 一定要接 3.3 V**，接 5 V 會讓 SCL/SDA 變 5 V。
- 全部元件一起用時，USB 供電可能不夠（未實測）。若板子重開機或顯示閃爍，改用 DC 變壓器（REG 跳線）。
