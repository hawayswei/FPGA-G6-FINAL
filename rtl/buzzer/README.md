# buzzer 子系統

| 項目 | 內容 |
|---|---|
| 負責人 | 整合者 |
| 狀態 | 已模擬（`sim/lcd/tb_lcd_buzzer.v` PASS）、已合成；**上板沒有聲音，硬體問題未解決**（2026-12-02，見下方） |
| 模組前綴 | `buz_` |
| 時脈 | 125 MHz `clk_i` |
| 重置 | 同步、低電位有效 `rst_n_i`（重置時不響） |

## 功能

Seeed Grove Buzzer v1.3（主動式，SIG 高電位就響；見 `hw_tests/buzzer`）。

| 系統狀態 | 聲音 |
|---|---|
| 平常 | 不響 |
| 詢問（ARE YOU OK?） | 每秒短嗶一次（100 ms） |
| 警報（跌倒或 SOS） | 響 250 ms、停 250 ms，一直重複到按 BTN0 解除 |

**BTN1 短按**：靜音開／關（LCD 第 1 行尾端顯示 `MU`）。按 BTN3 重置後會解除靜音。錄跌倒資料時若嫌吵，可以先開靜音。

## 模組清單

| 檔案 | 模組 | 用途 |
|---|---|---|
| `buz_alarm.v` | `buz_alarm` | 依系統狀態產生上表的聲音模式 |

## 需要的腳位

`constr/lcd_buzzer.xdc`：SIG = V15（Arduino AR4）。VCC 接 3.3 V、GND 接 GND、NC 不接。不要接 AR2（U13，設定期間狀態特殊）。

## 已知問題 / 待辦

- **2026-12-02 上板不響（未解決）**：主專案 SOS 時 LCD 顯示 `ALARM: SOS!`，蜂鳴器不響。改燒 11/30 驗證過的
  `hw_tests/buzzer` 測試檔也不響，但 LD0 有閃（FPGA 有輸出）；VCC 改直接接板上 3V3 仍不響。
  判斷是 FPGA 腳位之後的硬體問題（SIG 線是否在數位排座 AR4 而不是類比 A4、杜邦線、Grove 線序、模組本身），
  程式不需要改。下次先做：SIG 從 AR4 拔下直接碰 3V3，會響 → 查 SIG 到 AR4 這段；不響 → 查模組與 Grove 線。
- 時間參數（嗶聲長度、週期）在 `buz_alarm` 的 parameter，可依需求調整。
