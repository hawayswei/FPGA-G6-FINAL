# 整合請求：改用 5×3 跌倒閾值查表 `fall_thresh_lut`，並加上藍牙查詢指令 `?`

| 項目 | 內容 |
|---|---|
| 提出者 | member-b（2026-12-02） |
| 給 | 整合者 |
| 依據 | `docs/fall/ArmGuardian_Fall_Detection_LUT.xlsx` 第 1 頁 |
| 模擬 | 新模組各自的 testbench PASS；下面第 3 節的修改已在暫存副本套用並模擬，相關 testbench 全部 PASS（見第 4 節） |
| 合成 | **沒有做**（本機只有 Vivado 2024.1，團隊版本是 2019.2） |
| 上板 | **沒有做** |

## 1. 已經放進 member-b 的新檔案（不動任何既有檔案）

| 檔案 | 內容 |
|---|---|
| `rtl/fall/fall_thresh_lut.v` | 新查表：5 個身高區間 × 3 種敏感程度，輸出失重門檻、撞擊門檻、**最短失重時間**、撞擊視窗，另有 0.01 g 單位的門檻與區間編號（只給回報用） |
| `sim/fall/tb_fall_thresh_lut.v` | 掃過 mode 0–3 × 身高 0–255 cm 全部組合，和 Excel 逐格比對（7173 項，PASS） |
| `rtl/bluetooth/bt_cfg_report.v` | 收到 `?` 時用藍牙回傳目前設定，一行文字 |
| `sim/bluetooth/tb_bt_cfg_report.v` | 檢查回傳文字、線路忙碌時等待、傳送中改設定不會混到、連續兩次查詢（PASS） |
| `docs/fall/LUT_INTEGRATION_REQUEST.md` | 本檔 |

## 2. 已決定的設計選擇

1. **單位：沿用現有 24 位元格式，1 g = 256 LSB。** Excel 是 GY-521 的 8 位元格式（`>> 20`，1 g² = 16）；
   整合者已在 `acl_gy521` 把讀值右移 4 位（4096 → 256 LSB/g），所以這裡把 Excel 的 g 值換成 `round(g × 256)²`（0.5 進位），
   `fall_detect` 的架構不用改。（2026-12-02 第一版用的是 ADXL362 的 250，pull 到 GY-521 整合後改成 256。）
2. **模式編號：改成 Excel 的編號。** `0` = 老人（高敏感）、`1` = 成人（中敏感）、`2` = 運動（低敏感）、`3` 當成成人。
   **這和現有的 `bt_cmd_parser`、`fall_param_lut`、`fall_model.py` 相反（老人和成人對調）**，所以第 3 節的修改要一起套用。
3. **平板指令：沿用現有格式，另加 `?`。**

| 平板送出 | 意思 | FPGA 回傳 |
|---|---|---|
| `E` / `A` / `S`（大小寫都可） | 老人 / 成人 / 運動 | `SET` |
| `H170` | 身高 170 cm（100–220 之外會被忽略） | `SET` |
| `?` | 查詢目前設定 | `CFG A H170 L0.60 U3.00 F009 W053` |

回傳欄位：模式字母、身高（cm）、失重門檻（g）、撞擊門檻（g）、最短失重時間（點，10 ms）、撞擊視窗（點）。每行結尾 CR LF。

## 3. 需要整合者修改的檔案

以下修改都已在暫存副本實際套用並模擬過。

### 3.1 `rtl/fall/fall_detect.v`：最短失重時間改成輸入埠

```verilog
// 刪掉參數
    parameter               FF_MIN_SAMPLES  = 5,          // 50 ms of free fall arms the detector
// 加一個輸入（放在 window_i 後面）
    input  wire [7:0]         ff_min_i,         // free-fall samples in a row that arm the detector
// ST_IDLE 裡
    if (ff_cnt_r + 8'd1 >= FF_MIN_SAMPLES) begin   // 改成
    if (ff_cnt_r + 8'd1 >= ff_min_i) begin
```

檔頭註解的 `FF_MIN_SAMPLES` 也改成 `ff_min_i`。

### 3.2 `rtl/bluetooth/bt_cmd_parser.v`：新模式編號與 `?`

```verilog
    output reg  [1:0] mode_o       = 2'd1,          // 0 elderly, 1 adult, 2 sport (fall_thresh_lut)
    output reg  [7:0] height_o     = HEIGHT_DEFAULT,
    output reg        cfg_update_o = 1'b0,
    output reg        query_o      = 1'b0           // '?' received: report the settings

    localparam [7:0] CH_QUERY   = "?";
    localparam [1:0] MODE_ELDERLY = 2'd0;
    localparam [1:0] MODE_ADULT   = 2'd1;
    localparam [1:0] MODE_SPORT   = 2'd2;

    // reset：mode_o <= MODE_ADULT; query_o <= 1'b0;
    // 每個時脈開頭：query_o <= 1'b0;
    // case (ch)：
        CH_ADULT:   begin mode_o <= MODE_ADULT;   cfg_update_o <= 1'b1; end
        CH_ELDERLY: begin mode_o <= MODE_ELDERLY; cfg_update_o <= 1'b1; end
        CH_SPORT:   begin mode_o <= MODE_SPORT;   cfg_update_o <= 1'b1; end
        CH_HEIGHT:  begin digits_left_r <= 2'd3; value_r <= 10'd0; end
        CH_QUERY:   query_o <= 1'b1;
```

### 3.3 `rtl/bluetooth/bt_msg_tx.v`：加 `hold_i`，避免和回報同時送

```verilog
    input  wire       hold_i,          // 1 = do not start a new message (line in use)
    // ST_IDLE 裡
    if (any) begin            // 改成
    if (any && !hold_i) begin
```

只擋「開始新訊息」；已經在送的訊息不受影響，請求也不會遺失。

### 3.4 `rtl/top/guardian_top.v`

```verilog
    wire       cfg_query;                       // 和 cfg_update 放一起
    // u_bt_parser 加
        .query_o      (cfg_query)

    // 查表：fall_param_lut 換成 fall_thresh_lut
    wire [7:0]  fall_window, fall_ff_min;
    wire [8:0]  lft_cg, uft_cg;
    fall_thresh_lut u_fall_lut (
        .clk_i    (sysclk_i),
        .rst_n_i  (rst_n),
        .mode_i   (user_mode),
        .height_i (user_height),
        .lft_sq_o (lft_sq),
        .uft_sq_o (uft_sq),
        .ff_min_o (fall_ff_min),
        .window_o (fall_window),
        .lft_cg_o (lft_cg),
        .uft_cg_o (uft_cg),
        .band_o   ()
    );
    // u_fall_detect 加
        .ff_min_i       (fall_ff_min),

    // 藍牙輸出：兩個傳送端共用 bt_tx_o（閒置都是 1，所以用 AND）
    wire msg_tx, msg_busy, rep_tx, rep_busy;
    assign bt_tx_o = msg_tx & rep_tx;

    bt_cfg_report #(.CLKS_PER_BIT(UART_CLKS_PER_BIT)) u_bt_report (
        .clk_i       (sysclk_i),
        .rst_n_i     (rst_n),
        .query_i     (cfg_query),
        .line_busy_i (msg_busy),
        .mode_i      (user_mode),
        .height_i    (user_height),
        .lft_cg_i    (lft_cg),
        .uft_cg_i    (uft_cg),
        .ff_min_i    (fall_ff_min),
        .window_i    (fall_window),
        .tx_o        (rep_tx),
        .busy_o      (rep_busy)
    );
    // u_bt_msg 改成
        .hold_i  (rep_busy),
        .tx_o    (msg_tx),
        .busy_o  (msg_busy)
```

共用線路的規則：回報只在 `bt_msg_tx` 完全閒置（沒有待送訊息）時開始；回報期間 `bt_msg_tx` 不開始新訊息。
兩次回報之間會空出一個時脈，讓等待中的警報先送，所以**警報優先於回報**。

`rtl/fall/fall_param_lut.v` 換掉後不再使用，可以刪除（或保留當參考，`create_project.tcl` 加進專案也不影響）。

### 3.5 `tools/fall_model.py`、`tools/gen_fall_vectors.py`、`tools/analyze_trials.py`

- `fall_model.py`：
  - `G_LSB = 256`（配合 `acl_gy521`；檔頭說明的 250 / ADXL362 一起改）
  - `MODE_ELDERLY, MODE_ADULT, MODE_SPORT = 0, 1, 2`
  - `param_lut()` 改成和 `fall_thresh_lut.v` 相同的表，回傳 `(lft_sq, uft_sq, ff_min, window)`
  - 門檻用整數算：`lsb = (cg * G_LSB + 50) // 100; sq = lsb * lsb`。
    **不要用浮點數**：例如 2.65 在浮點數裡是 2.6499…，0.5 進位的邊界值會算錯。
- `gen_fall_vectors.py`：`lft_sq, uft_sq, ff_min, window = param_lut(MODE_ADULT, 170)`，`FallDetector(..., ff_min_samples=ff_min)`
- `analyze_trials.py`：同樣多接一個 `ff_min`，傳給 `fm.run(..., ff_min_samples=ff_min)`（兩處）；摘要文字的 `fall_param_lut.v` 改成 `fall_thresh_lut.v`。

### 3.5a `rtl/fall/fall_detect.v` 其他還是 250 刻度的常數（建議一起改）

換成 GY-521 後，`fall_detect` 裡下面三個參數仍是以 1 g = 250 算的，差約 5%（平方值），建議改成 256 刻度：

| 參數 | 現值（250） | 256 刻度 |
|---|---|---|
| `STILL_LO_SQ`（0.8 g）² | 40000 | 41943（= 204.8²，或取 205² = 42025） |
| `STILL_HI_SQ`（1.2 g）² | 90000 | 94249（= 307²） |
| `POSTURE_DOT_MAX` cos45° × (1 g)² | 44000 | 46340 |

`fall_model.py` 的 `FallDetector` 預設值要同步。這部分不在本次查表範圍內，下面的模擬沒有改這三個值。

### 3.6 testbench

- `sim/fall/tb_fall_detect.v`：`fall_param_lut` 換成 `fall_thresh_lut`，`mode_i` 用 `2'd1`（成人），接上 `ff_min_o` → `ff_min_i`。之後重跑 `python tools/gen_fall_vectors.py`。
- `sim/bluetooth/tb_bt_link.v`：預設模式改成 `2'd1`；`E` → `2'd0`、`a` → `2'd1`；`bt_msg_tx` 接 `.hold_i(1'b0)`；可加一項檢查 `?` 產生一次 `query_o`。

### 3.7 文件

- `rtl/fall/README.md`、`rtl/bluetooth/README.md`：模組清單與介面表。
- `docs/TUNING.md`：第 19、21、35 行（閾值改在 `fall_thresh_lut.v`、最短失重時間改由查表決定、單位 1 g = 256）。
- `docs/manual/02-board-test-guide.md` 約第 168–181 行的藍牙指令表：加上 `?` 與回覆 `CFG ...`（`A`/`E`/`S`/`H165` 不變，預設仍是成人）。
- `docs/manual/03-fall-experiment-guide.md` 第 154、241 行：「統計程式以 1 g = 250 計算」與「填進 `fall_param_lut.v`」要改。
- `rtl/accel/README.md` 第 22 行：「`rtl/fall/` 的門檻與 `fall_model.py` 沒有改」換查表後不再成立。
- `docs/fall/README.md` §2.2 #2–#4（這次已處理）。

### 3.8 和 2026-12-02 GY-521 整合的關係

`acl_gy521.v`、`capture.tcl`、`rtl/accel/README.md` 的決定是「256 和 250 只差 2.4%，門檻與 `tools/` 維持 250」。
本請求的查表改用 256，是因為新表的數值都要重新放進硬體，順便對齊實際刻度；
**但 `fall_model.py` 的 `G_LSB` 必須和查表同一個刻度**，否則 Python 模型與硬體不再逐位元一致。
若整合者想維持 250，告訴 member-b，把 `fall_thresh_lut.v` 的平方值改回 250 版（第一版已算好）即可，其他設計不受影響。

## 4. 暫存副本的模擬結果（2026-12-02，xsim 2024.1，已含 GY-521 整合後的 `guardian_top`）

| Testbench | 結果 |
|---|---|
| `tb_fall_thresh_lut`（256 刻度） | PASS，7173 項 |
| `tb_bt_cfg_report` | PASS，136 個字元 |
| `tb_fall_detect`（新查表，成人 170 cm：0.60 g / 3.00 g / 9 點 / 53 點，`G_LSB = 256`） | PASS，9023 筆，3 次跌倒，與 Python 模型一致；`gen_fall_vectors.py` 的 10 個情境全部符合預期 |
| `tb_acl_gy521` | PASS（沒有修改，確認不受影響） |
| `tb_bt_link`（新編號） | PASS |
| `tb_ctrl_guardian` | PASS（沒有修改，確認不受影響） |
| 臨時整合測試：parser + 查表 + 回報 + 訊息共用一條線 | PASS：先回報後警報、先警報後回報兩種順序都沒有字元交錯 |
| `guardian_top` elaborate（ILA 用空殼代替） | 通過，沒有接線錯誤 |

## 5. 要注意的地方

- **Excel 的數值都是估算，沒有實測依據。** 撞擊視窗（450–560 ms）比原本的 600–750 ms 短，慢的跌倒可能被漏掉（`docs/fall/README.md` §2.2 #5）。錄完實驗資料後要重新決定。
- 預設值（重置後、平板還沒設定前）是**成人、170 cm**：0.60 g / 3.00 g / 90 ms / 530 ms
  （平方值 23716 / 589824）。
- 改模式編號後，平板 App 送的字母不用變（`E`、`A`、`S`），只有 FPGA 內部編號改了。
