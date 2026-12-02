# hw_tests/gy521_mpu6050 — GY-521（MPU-6050）I2C 相容性測試

獨立的硬體測試，**不屬於 `guardian_top`**，`scripts/check.tcl` 與
`scripts/create_project.tcl` 不會讀這個資料夾。目的：確認 GY-521 能在 PYNQ-Z2 上
用 I2C 讀到 WHO_AM_I 與三軸加速度。2026-11-30 已決定 GY-521 取代 PmodACL2 當主專案的加速度計；
整合進 `rtl/`、`guardian_top` 是之後的步驟，這裡只做測試。

| 檔案 | 內容 |
|---|---|
| `rtl/gy521_i2c_master.v` | I2C 位元組主控端，可寫也可讀（repeated START、主控端 ACK/NACK、bus clear），開汲極輸出，約 100 kHz。由 `ssd1306_i2c_master.v` 改寫 |
| `rtl/gy521_accel_reader.v` | **可重用的讀取模組**：bus clear → WHO_AM_I → 喚醒 → 設量程 → 固定取樣率連續讀，輸出 signed 16-bit `ax_o/ay_o/az_o` 與單一時脈 `sample_valid_o` |
| `rtl/gy521_test_top.v` | 測試頂層：接上讀取模組，LED/RGB 顯示、選用 1602A LCD |
| `constr/gy521_test.xdc` | 腳位：SCL = P15、SDA = P16（Arduino 排座 `SCL`/`SDA`），LCD 在 AR8–AR13 |
| `sim/mpu6050_model.v` | MPU-6050 I2C 從端行為模型（只供模擬） |
| `sim/gy521_test_tb.v` | 自我檢查測試平台（35 項檢查；`-d CLONE` 測 WHO_AM_I ≠ 0x68 的情況） |
| `build.tcl` | 非專案模式建置，輸出 `build/gy521_test/gy521_test.bit` |

LCD 驅動直接引用 `hw_tests/lcd1602/rtl/lcd1602_driver.v`（未修改）。

## 1. 模組（依使用者照片判斷，2026-11-30）

- 藍色 PCB，絲印 `GY-521`，8 腳，順序 `VCC GND SCL SDA XDA XCL AD0 INT`。
- 正面中央一顆 24 腳 QFN 晶片，判讀為 MPU-6050（印字很小，是否原廠無法從照片確認）；
  以上電後讀到的 WHO_AM_I 為準（0x68 = MPU-6050；讀到其他值見疑難排解）。
- VCC 腳旁有一顆 3 腳 SOT-23 元件，推測是 3.3 V 穩壓 IC（LDO）。
- SCL/SDA 旁兩顆標 `222` 的電阻 = 2.2 kΩ，推測是 SCL/SDA 的上拉電阻，接到穩壓後的電源。
  VCC 接 PYNQ 的 3.3 V 時，SCL/SDA 高電位不會超過 3.3 V，FPGA 腳位安全。
- AD0 旁一顆 `472` = 4.7 kΩ，推測把 AD0 下拉到 GND → AD0 不接時位址 **0x68**。
- `PWR` LED 旁 `102` = 1 kΩ（LED 限流）。
- 上面「推測」的部分是依常見 GY-521 電路與絲印判斷，沒有電路圖可對照。

## 1a. 讀取模組 `gy521_accel_reader`（給主專案整合用）

| 參數 | 預設 | 說明 |
|---|---|---|
| `I2C_ADDR` | `7'h68` | AD0 不接或接 GND |
| `ACCEL_FS` | `2'd2` | 寫入 ACCEL_CONFIG (0x1C) 的 AFS_SEL：0 = ±2 g、1 = ±4 g、**2 = ±8 g**、3 = ±16 g |
| `SAMPLE_CYC` | `1_250_000` | 取樣週期（時脈數），125 MHz 下 = **100 Hz**；一次讀取約 1 ms，不可小於約 130_000 |
| `QTR_CYC` | `313` | 1/4 SCL 週期，99.8 kHz |
| `PWR_CYC` / `RETRY_CYC` | `12_500_000` | 上電等待 / 失敗後等待（100 ms） |

| 埠 | 說明 |
|---|---|
| `scl_i`, `sda_i` | 腳位原始電位（模組內同步） |
| `scl_low_o`, `sda_low_o` | 1 = 拉低；頂層寫成 `assign pin = low ? 1'b0 : 1'bz;`（開汲極） |
| `ax_o`, `ay_o`, `az_o` | signed 16-bit 原始值 |
| `sample_valid_o` | 新樣本出來時拉高 1 個時脈（100 Hz） |
| `valid_o` | 資料有效（NACK 或匯流排卡住時清 0） |
| `who_o`, `who_seen_o` | WHO_AM_I 讀值 |
| `nack_o`, `stuck_o` | 最近一次失敗原因 |

取樣週期由獨立計時器決定，跟 I2C 交易長度無關（模擬中兩次 `sample_valid_o` 間隔正好 `SAMPLE_CYC`）。

### 量程與換算（給 `rtl/fall/`、`tools/fall_model.py`）

- 本測試設定 **±8 g → 4096 LSB/g**（MPU-6050 datasheet 中 AFS_SEL = 2 的靈敏度）。平放時 Z ≈ +4096（0x1000）。
- 主專案目前的門檻假設 ADXL362 ±8 g：**1 g ≈ 250 LSB**。兩者差約 16.4 倍。
- 整合時可選：(a) 門檻改用 4096 LSB/g 重算（平方值變大，要注意位寬）；
  (b) 讀值算術右移 4 位（`>>> 4`）→ 256 LSB/g，與 250 只差 2.4%，門檻幾乎不用動，
  範圍也變成 −2048…+2047，與 ADXL362 的 12 位元相同。
  這只是建議，尚未決定，也還沒改 `rtl/fall/`。

## 2. 安全原則

1. **GY-521 的 VCC 接 PYNQ-Z2 的 3V3，不接 5V。**
2. FPGA 只會把 SCL/SDA 拉到 0 或放開（Z），**永遠不輸出 1**（開汲極），短路到 GND
   也不會有大電流。XDC 另外開 FPGA 內部上拉當備援。
3. 接線、拔線都在**斷電**時做。
4. XDA、XCL、AD0、INT **不接**。杜邦線若是 8 條連在一起，這 4 條的另一端（公頭）要用
   膠帶包起來，或把這 4 條從模組上拔掉，避免金屬頭碰到板子。

## 3. 接線（板子先斷電）

與 `docs/WIRING.md` §4.3 一致（兩者不一致時以 WIRING.md 為準並回報）。
杜邦線顏色**不代表功能**：**照片中的紅線接的是 SDA，不是電源**。一律看 GY-521 背面絲印。

| GY-521 腳（絲印） | 照片中的線色（依照片，請自行核對） | 接到 | FPGA 腳 |
|---|---|---|---|
| VCC | 白 | 麵包板**右 + 軌（3.3 V，來自 PYNQ `3V3`）**；沒用麵包板時直接插 Arduino 電源排座 `3V3`。**不接 5 V** | — |
| GND | 黑 | 麵包板右 − 軌（或電源排座 `GND`） | — |
| SCL | 灰／棕 | Arduino 數位排座 `SCL`（最末端：AR8…AR13、GND、AREF、SDA、**SCL**） | P15 |
| SDA | 紅 | Arduino 數位排座 `SDA`（緊鄰 SCL） | P16 |
| XDA | 橙 | 不接（線尾包膠帶或從排線撕開） | — |
| XCL | 黃 | 不接 | — |
| AD0 | 綠 | 不接（懸空 = 位址 0x68） | — |
| INT | 藍 | 本測試不接（主專案預留 AR7 = U17） | — |

- 與 OLED 測試完全相同的兩個孔（OLED 實測 SCL = P15、SDA = P16，課程 XDC 寫反）。
- OLED 若同時接在同一組 SCL/SDA 上也不衝突（0x3C 與 0x68），但本測試只跟 0x68 說話。
- 選用：1602A LCD 照 `hw_tests/lcd1602/README.md` 接在 AR8–AR13（5 V、RW 接 GND）。
  沒接 LCD 也可以，只是少了數值顯示。

## 4. 上電前檢查清單

- [ ] 電源開關 OFF / USB 未插
- [ ] GY-521 `VCC`（白線）插在 **3.3 V**（右 + 軌或 `3V3`；不是 5 V 軌、不是 VIN）
- [ ] 紅線（SDA）沒有被當成電源線插到 + 軌
- [ ] `GND` 插在 GND
- [ ] `SCL`→`SCL`、`SDA`→`SDA`（對調不會燒壞，只會 NACK）
- [ ] XDA、XCL、AD0、INT 的線頭已包好或已拔掉
- [ ] 模組背面沒壓在金屬物上
- [ ] 上電後 GY-521 的 `PWR` 小燈亮（不亮 → 立刻斷電，檢查 VCC/GND）

## 5. 板上顯示

| 指示 | 意義 |
|---|---|
| RGB **LD4** 綠 | WHO_AM_I = 0x68，資料持續讀取中 **（通過）** |
| LD4 黃 | 晶片有回應，但 WHO_AM_I 不是 0x68（相容晶片），資料仍照常讀 |
| LD4 紅 | NACK：沒有裝置回應（接線、電源、位址） |
| LD4 藍 | SCL 或 SDA 在閒置時被拉低（短路到 GND、線插錯） |
| LD4 不亮 | 剛上電／剛按 BTN0，還沒完成第一次讀取 |
| RGB **LD5** | 重力方向所在的軸：紅 = X、綠 = Y、藍 = Z；恆亮 = 正方向，閃爍 = 負方向 |
| `SW0` = 0（傾斜模式，預設） | LD0 = X 正向傾斜、LD1 = X 負向、LD2 = Y 正向、LD3 = Y 負向（> 0.375 g，約 22°） |
| `SW0` = 1（狀態模式） | LD0 = WHO_AM_I 是 0x68、LD1 = 每秒心跳、LD2 = 錯誤（NACK/卡住）、LD3 = 資料在跑（約 0.35 s 切換一次） |
| `SW1` = 1 | 凍結顯示數值 |
| `BTN0` | 重新開始整個流程 |
| LCD（選用） | 第 1 行 `X=hhhh  Y=hhhh`、第 2 行 `Z=hhhh  ID=68 OK`（16 位元原始值，16 進位；±8 g 時 1 g = 0x1000） |

### 預期的傾斜反應

軸向以 GY-521 正面絲印的 X/Y 箭頭為準。

| 擺法 | LD0–LD3 | LD5 | LCD 大約 |
|---|---|---|---|
| 平放，晶片朝上 | 全暗 | 藍色恆亮（+Z） | Z ≈ 1000 |
| 翻面，晶片朝下 | 全暗 | 藍色閃爍（−Z） | Z ≈ F000 |
| 往某一邊傾斜 > 22° | 亮 LD0/LD1/LD2/LD3 其中一顆（斜向可能兩顆） | 傾斜到超過 45° 時變紅或綠 | X 或 Y 變大 |
| 側立（X 軸垂直） | LD0 或 LD1 | 紅色 | X ≈ 1000 或 F000 |

因為 X/Y 軸的正負方向依模組上的箭頭而定，哪一顆亮不重要，**重點是傾斜時有反應、放平時全暗**。

## 6. 疑難排解

| 現象 | 可能原因 | 處理 |
|---|---|---|
| GY-521 `PWR` 燈不亮 | VCC/GND 沒接好 | **先斷電**，重插 VCC→3V3、GND→GND |
| LD4 紅（NACK） | SCL/SDA 對調、線鬆、AD0 被接到高電位（位址變 0x69） | 斷電檢查；確認 AD0 沒接 |
| LD4 藍（卡住） | SCL 或 SDA 碰到 GND、插到 GND 孔 | 斷電檢查 SCL/SDA 兩條線 |
| LD4 黃 | 相容晶片（常見 WHO_AM_I：0x70 = MPU-6500、0x98 等），不是故障 | 記下 LCD 上的 ID；加速度暫存器位置相同，資料仍可用 |
| 全部 LED 不亮、LD4 也不亮 | 沒燒錄成功或板子沒電 | 重新燒錄 |
| LD4 綠但 LED 不隨傾斜變化 | 數值固定 → 可能 `SW1`（凍結）在 ON | 把 SW1 撥到 OFF |
| 拿起模組、拉動線時 LD4 偶爾閃紅 | 杜邦線接觸不良，I2C 瞬間斷線（2026-11-30 實測） | 不用處理，約 0.1 s 自動恢復；正式作品要把線固定好 |
| **LCD 亂碼，而且一直跳動**（GY-521 的 LED 正常） | LCD 4 位元模式「錯位」：多收或少收一個 E 脈衝後，每個字元的高、低 4 位被拆開拼錯，連「換行」指令也變成資料，所以畫面一直變。本測試只在開機／BTN0 時初始化 LCD 一次，錯位後不會自己恢復。可能的觸發：杜邦線鬆掉又馬上接回（使用者推測），或燒錄時 FPGA 腳位短暫浮動、E 線雜訊 | **按 BTN0** 重新初始化就恢復（2026-12-02 實測）。不會傷害 LCD。若常發生，可改成每次畫面更新前重送 `3,3,3,2` 同步指令（不清畫面），錯位就會自動恢復 |

## 7. 模擬與建置

```
cd <scratch folder>
xvlog.bat <repo>/hw_tests/gy521_mpu6050/rtl/*.v <repo>/hw_tests/lcd1602/rtl/lcd1602_driver.v <repo>/hw_tests/gy521_mpu6050/sim/*.v
xelab.bat -timescale 1ns/1ps gy521_test_tb -s tb
xsim.bat tb -runall
```

加上 `xvlog.bat -d CLONE ...` 測 WHO_AM_I = 0x70 的情況。建置：

```
D:/Xilinx/Vivado/2019.2/bin/vivado.bat -mode batch -source hw_tests/gy521_mpu6050/build.tcl
```

## 8. 實測紀錄

- 2026-11-30 模擬：一般版與 CLONE 版都 `TB RESULT: PASS`（35 項檢查）。
- 2026-11-30 建置：WNS +2.425 ns，0 critical warning，519 LUT / 468 FF；P15/P16 有 PULLUP。
- 2026-11-30 上板：**通過**。
  - 接線照第 3 節（VCC 白線 → 3.3 V、GND 黑線、SCL → Arduino `SCL` = P15、SDA 紅線 → Arduino `SDA` = P16，
    XDA/XCL/AD0/INT 不接）。OLED 同時接在同一組 SCL/SDA 上，不影響。
  - SW0 = 1：LD0 亮（WHO_AM_I = 0x68，確認是 MPU-6050 或回報相同 ID 的晶片）、LD1 每秒心跳、LD3 持續切換（資料在跑）。
  - SW0 = 0：平放 LD0–LD3 全暗、LD5 藍色恆亮；往四個方向傾斜時 LD0–LD3 各自會亮，
    斜得多時 LD5 依方向變紅（X）或綠（Y）；翻面時 LD5 藍色閃爍。
  - 選用的 1602A LCD（AR8–AR13）有顯示 X/Y 軸數值（使用者回報）。
  - LD4 平時綠色，**只在拿起模組、拉動杜邦線時偶爾閃紅**（NACK），放在桌上不碰時不會出現 →
    判斷是杜邦線接觸不良，不是設計問題；讀取模組會在約 0.1 s 後自動恢復。
  - 給主專案：穿戴時線會動，建議 (1) 改用焊接或有卡榫的接頭、線材固定好；
    (2) 跌倒判斷要能容忍 `valid_o` 短暫掉成 0（偶發 NACK 時約缺 10–15 個樣本）。
- 2026-12-02 換一組新杜邦線後重測：用同一個 bitstream 重新燒錄（DONE = 1）。GY-521 部分正常，
  測試結束。換線後動線時 LD4 是否仍會閃紅，這次沒有記錄。
  - **現象**：燒錄後 LCD 顯示亂碼，而且一直跳動變化；LCD 的線這次沒有動過（只換了 GY-521 的線）。
  - **處理**：按 BTN0 後立刻恢復正常顯示。
  - **判斷**：LCD 4 位元錯位（見第 6 節），與 GY-521、I2C 無關。觸發原因沒有確定，可能是接線鬆掉又馬上接回，
    或燒錄時 E 線出現雜訊脈衝。
  - **經驗**：LCD 出現「一直跳動的亂碼」時，先按 BTN0（重新初始化），不要先懷疑感測器或改程式。
