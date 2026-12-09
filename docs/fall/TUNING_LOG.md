# 跌倒門檻調整紀錄（TUNING_LOG）

每次改 `rtl/fall/fall_thresh_lut.v`、`fall_detect.v` 的參數，或 `guardian_top.v`
裡和跌倒判斷有關的設定，都在這裡加一節：改了什麼、為什麼、用哪些資料驗證。
新的放在最下面。

---

## 2026-12-09 方案 C：成人失重門檻放寬 + 打開姿勢檢查

### 1. 改了什麼

| 項目 | 檔案 | 改前 | 改後 |
|---|---|---|---|
| 成人失重門檻 LFT | `rtl/fall/fall_thresh_lut.v` | 0.60 g（`lft_sq` 23716） | **0.70 g**（32041） |
| 成人最短失重時間 ff_min | 同上，五個身高區間 | 7～10 筆（70～100 ms，依身高） | **5 筆（50 ms），所有身高** |
| 姿勢檢查 `posture_en` | `rtl/top/guardian_top.v` | 固定 0（關閉） | **SW1 關閉時開啟（成人、老人模式都檢查）** |
| 姿勢角度門檻 | `guardian_top.v` 覆寫 `fall_detect` 的 `POSTURE_DOT_MAX` | 45°（46341，模組預設，未啟用） | **25°（59396 = cos 25° × 65536）** |
| Python 模型 | `tools/fall_model.py` | — | 同步上面數值；新增 `TOP_POSTURE_DOT_MAX`、`top_posture_en()` |
| 檢查工具 | `tools/check_trials.py` | table 欄不含姿勢檢查 | table 欄依 `guardian_top` 規則套用 25° 姿勢檢查 |
| 測試 | `sim/fall/tb_fall_thresh_lut.v`、`sim/fall/fall_vectors.mem` | — | 期望值更新；向量重新產生 |

不變的部分：撞擊門檻 UFT、失重到撞擊的時間窗（依身高）、老人模式的查表數值（老人模式只多了姿勢檢查）、
SW1 低門檻測試模式（0.8 g / 30 ms / 1.8 g，不檢查姿勢）。運動模式依決定**不再使用**，
數值保留原樣但沒有驗證。

### 2. 為什麼改

資料：2026-12-09 用 ILA 錄的 `data/trials/*_P_*.csv`（受測者 P，150 cm）與
`*_B_*.csv`（受測者 B，185 cm），感測器綁在手臂上，備註在 `data/trials/heights.txt`。
有效 23 筆：跌倒 10、日常動作 13（排除沒跌的 `fall_front_P_01`、資料截斷的
`adl_sit_P_01/02`、靜止基準 `static_P_00`）。

1. **漏判：失重門檻 0.6 g 太嚴。** 側跌和部分後跌不是自由落體，|a| 只掉到 0.5～0.7 g，
   或低於 0.6 g 只持續 20～60 ms（例：`fall_right_P_01` 最低 0.56 g；`fall_left_P_01`
   低於 0.6 g 只有 50 ms；`fall_back_B_01` 只有 40 ms）。原查表 10 筆跌倒只抓到 5 筆。
2. **誤判：用力坐下、原地跳的波形和跌倒一樣。** 這些動作也有深度失重（最低 0.07～0.23 g、
   持續 170～380 ms）和 3～10 g 的撞擊。原查表在板子上實際把 `adl_sit_P_01/02/04/05`、
   `adl_jump_P_01`、`adl_jump_B_01` 判成跌倒（LCD 出現 ARE YOU OK?）。
3. **能分開的是撞擊後的手臂方向。** 跌倒後手臂重力方向多半轉 29°～112°；坐下、跳躍只轉
   8°～22°。`fall_detect.v` 本來就有姿勢檢查，只是在 `guardian_top` 被關掉。
4. **為什麼是 0.7 g 而不是 0.8 g：** 0.8 g 會讓 `adl_sit_B_02`（姿勢角 28°）和
   `adl_lie_B_01`（躺下過快）誤判。受測者 B 走路時 |a| 最低到 0.69 g，所以門檻不能再往上。
5. **為什麼 ff_min 改成 50 ms：** 0.7 g 下側跌的失重時間只有 70～130 ms，原本 100 ms 的
   要求會漏掉；誤判則由姿勢檢查擋下。

### 3. 怎麼選出來的

用 `tools/fall_model.py`（與 RTL bit-exact）重放 23 筆，掃描 180 組參數：
LFT 0.6 / 0.7 / 0.8 g × ff_min（查表 / 5 / 8 筆）× UFT（查表 −0.5～+1.0 g）×
姿勢檢查（關 / 15° / 20° / 25° / 30°）。依「漏判 + 誤判」最少排序。

| 方案 | 跌倒抓到 | 日常誤判 |
|---|---|---|
| 原查表（0.6 g、查表 ff_min、無姿勢檢查） | 5/10 | 4/13 |
| 0.8 g + 25°（中途提出的方案） | 7/10 | 2/13 |
| **方案 C（0.7 g、50 ms、25°）** | **8/10** | **0/13** |

方案 C 對 UFT −0.5～+1.0 g、姿勢角 25°～30° 結果不變，不是卡在單一數值上。

### 4. 已知限制

- 仍漏判 2 筆向前跌：`fall_front_B_01`（軟性前跌，撞擊只有 2.04 g、姿勢角 6°）、
  `fall_front_B_02`（撞擊 10.31 g，但手臂只轉 21°）。這兩筆的特徵和用力坐下重疊，
  掃過的組合都無法在不增加誤判的情況下抓到。
- 只有 2 位受測者、每個動作 1～2 筆；換人、換配戴位置可能不同。
- 姿勢角 25° 的餘裕小：跌倒最小 29°（`fall_front_P_02`），日常最大 22°（`adl_sit_P_03`）。
- 老人模式的查表數值沒有用實測資料驗證；姿勢檢查依使用者決定（2026-12-09）同樣開啟，因為誤判（坐下、跳躍）的成因和模式無關。

### 5. 驗證

- `tools/check_trials.py` 重放：150 cm 跌倒 5/5、185 cm 跌倒 3/5，日常 0 誤判。
- xsim：`tb_fall_thresh_lut` 7173 checks 0 errors、`tb_fall_detect` TB PASS（與 Python 模型一致）。
- Build／上板：見同日 `docs/agent-log/member-a.md`。

### 6. 錄製方法的教訓

撞擊會讓 USB/JTAG 讀取出錯（Vivado：*Reading intermittently wrong data from core*），
造成 ILA 提早結束或資料截斷。錄製時要把 JTAG 降到 3 MHz（`PARAM.FREQUENCY 3000000`），
並在錄製期間不讀板子：`run_hw_ila` → 等待 `depth × 10 ms + 2 s` → `upload_hw_ila_data`。
`scripts/capture.tcl` 目前還是 `wait_on_hw_ila` 的寫法，待更新。

### 7. 上板結果與下一步（2026-12-09 收工時）

- 上板（`guardian_planC2_1209.bit`）：成人、老人模式的手測（甩動不轉向不觸發、轉向 ≥ 25° 觸發、
  用力坐下不觸發）與 SW1 展示模式都符合預期；受測者 P（150 cm）與 B（185 cm）配戴實際跌倒都有觸發。
- 合併 member-a 的 9bed529（LD5 紅燈）後的版本另外 build，尚未上板。
- 下一步（2026-12-10）：
  1. 錄中間身高 **167 cm**（身高區間 160–169，撞擊門檻 2.90 g）同一套清單：
     fall front/back/left/right、adl walk/sit×2（用力）/stand/lie/jump，受測者代號用 **C**。
  2. 用 `tools/check_trials.py` 與 bit-exact 掃描把三位受測者合併統計（漏判、誤判）。
  3. 決定是否微調：重點看姿勢角 25° 的餘裕（跌倒最小 29°、日常最大 22°）、
     撞擊門檻是否該依身高改、仍漏判的向前跌（`fall_front_B_01/02`）。
  4. 錄製一律 JTAG 3 MHz、錄製中不讀板子；把這個做法寫進 `scripts/capture.tcl`。
