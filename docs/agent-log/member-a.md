# member-a agent log

## 2026-12-02  李緒威 / Claude Code
- 做了什麼：GY-521 整合進 guardian_top（取代 ACL2）；建立 build.tcl；修 capture.tcl 觸發；建立 agent 規則與 agent-log
- 改了哪些檔：rtl/accel/acl_gy521.v 等、rtl/top/guardian_top.v、constr/gy521.xdc（刪 acl2.xdc）、scripts/build.tcl、scripts/capture.tcl、docs/manual/02、03、CLAUDE.md、docs/AI_RULES.md
- 驗證：tb_acl_gy521 PASS；實作 WNS +1.616 ns；上板 ILA 靜止 1.05-1.10 g
- 沒做完 / 下一步：錄跌倒資料，用 docs/fall Excel 參數驗證後再改 fall_param_lut.v
- 給其他人的訊息或問題：Pull 後在 Vivado 執行一次 scripts/create_project.tcl

## 2026-12-02  李緒威 / Claude Code
- 做了什麼：整合 member-b 的 REQUESTS #2：fall_param_lut 換成 5×3 查表 fall_thresh_lut、最短失重時間改成 fall_detect 輸入、藍牙 `?` 查詢回報（bt_cfg_report 與 bt_msg_tx 共用 TX 線）；模式編號沿用 0 成人 1 老人 2 運動；fall_detect 與 tools/ 全面改成 1 g = 256
- 改了哪些檔：rtl/fall/fall_thresh_lut.v、fall_detect.v（刪 fall_param_lut.v）、rtl/bluetooth/bt_cfg_report.v、bt_cmd_parser.v、bt_msg_tx.v、rtl/top/guardian_top.v、tools/fall_model.py 等、sim/（新增 tb_bt_tx_share.v）、docs/TUNING.md、manual 02/03、各 README、CLAUDE.md
- 驗證：2019.2 xsim 全部 12 個 testbench PASS；build PASS，WNS +0.596 ns（最差路徑在 ILA 內部）；上板沒測
- 沒做完 / 下一步：上板測 `?` 回報與跌倒偵測；錄實驗資料後重新決定 Excel 的門檻與撞擊視窗（450–560 ms 可能太短）
- 給其他人的訊息或問題：member-b 之後新增請求請在 REQUESTS.md 加一列；Pull 後在 Vivado 重跑 scripts/create_project.tcl（fall_param_lut.v 已刪）

## 2026-12-02  李緒威 / Claude Code
- 做了什麼：1602A LCD 與蜂鳴器整合進 guardian_top。LCD 平常顯示 X/Y/Z（g）與模式／身高；跌倒後顯示 `ARE YOU OK?` 倒數、撞擊峰值 PK 與門檻 TH；警報顯示 FALL / SOS；每次畫面更新重送 4-bit 同步，亂碼會自己恢復。蜂鳴器：詢問每秒短嗶、警報 250 ms 響停；BTN1 靜音。build.tcl 改成 WNS < 0 時回報 FAIL
- 改了哪些檔：rtl/lcd/（lcd_1602_driver、lcd_status_screen、lcd_peak_meter、README）、rtl/buzzer/（buz_alarm、README）、rtl/top/guardian_top.v、constr/lcd_buzzer.xdc、sim/lcd/tb_lcd_buzzer.v、scripts/build.tcl、docs/PIN_MAP.md、docs/manual/02、CLAUDE.md（前綴 lcd_、buz_）、hw_tests/buzzer/README.md
- 驗證：tb_lcd_buzzer PASS；build WNS +0.819 ns（前兩次 -1.685 / -1.854 ns，已把開根號與文字格式化改成多級暫存器）；上板 LCD 各畫面正確；跌倒用手拿感測器模擬（沒有配戴）能觸發詢問與警報
- 沒做完 / 下一步：**蜂鳴器上板不響**，連 hw_tests/buzzer 測試檔也不響但 LD0 有閃 → 硬體問題，步驟見 rtl/buzzer/README.md；配戴後正式錄跌倒資料（03 手冊、Excel 參數驗證）
- 給其他人的訊息或問題：Pull 後在 Vivado 重跑 scripts/create_project.tcl（新增 rtl/lcd、rtl/buzzer、constr/lcd_buzzer.xdc）；BTN1 現在是蜂鳴器靜音

## 2026-12-06  李緒威 / Claude Code
- 做了什麼：LCD 閃爍修正（不再每次更新都重送 3,3,3,2 同步，改成開機與 BTN2 長按才重新初始化；X/Y/Z 每 4 次更新一次）；SW1 改成低門檻測試模式（姿勢檢查關閉）；BTN2 短按＝成人模式、BTN3 短按＝老人模式、BTN3 按住 3 秒＝重置；LCD 第 2 行改顯示體溫（HI/LO/NO TMP3），身高不再顯示；新增 hw_tests/bt_echo
- 改了哪些檔：rtl/lcd/lcd_status_screen.v、rtl/top/guardian_top.v、sim/lcd/tb_lcd_buzzer.v、hw_tests/bt_echo/、rtl/*/README.md、docs/manual/02、03、docs/TUNING.md
- 驗證：tb_lcd_buzzer PASS；build PASS WNS +0.835 ns；上板 LCD 不再閃、按鈕模式與溫度顯示正常、跌倒時 LCD 與藍牙警示正常（藍牙之前不通是模組插錯 Pmod 位置）
- ILA 一筆真實跌倒：撞擊 4.5 g，但失重最低只到約 0.7 g、低於 0.6 g 只有 30 ms → 正式成人門檻（< 0.6 g 持續 90 ms）抓不到；門檻待多錄資料後重訂
- 沒做完 / 下一步：蜂鳴器仍不響（硬體）；fall_thresh_lut 的失重門檻依實測重訂；藍牙 Hnnn 指令會把模式改回藍牙最後指定的模式
- 給其他人的訊息或問題：按鈕功能變了（BTN3 要按住 3 秒才重置）；Pull 後在 Vivado 重跑 scripts/create_project.tcl

## 2026-12-06（晚）  李緒威 / Claude Code
- 做了什麼：藍牙 Hnnn 設身高時不再改變模式（bt_cmd_parser 新增 mode_set_o，只在 A/E/S 脈衝）；設定模式或身高後 LCD 第 1 行顯示 `SET A 175cm` 3 秒；新增 tools/check_trials.py（ILA 錄的跌倒資料用 fall_model 重跑，比對目前查表、SW1 低門檻與候選門檻）；新增 acl_mpu6050_6axis 六軸讀取（尚未接進 top）
- 改了哪些檔：rtl/bluetooth/bt_cmd_parser.v、rtl/top/guardian_top.v、rtl/lcd/lcd_status_screen.v、sim/bluetooth/tb_bt_link.v、sim/lcd/tb_lcd_buzzer.v、tools/check_trials.py、rtl/accel/acl_mpu6050_6axis.v、sim/accel/tb_acl_mpu6050_6axis.v、README 與手冊 02
- 驗證：tb_lcd_buzzer、tb_bt_link、tb_acl_mpu6050_6axis PASS；build PASS WNS +0.703 ns（guardian_btheight_1206.bit 已上板使用）；check.tcl PASS
- 沒做完 / 下一步：A 模式 185 cm 真實跌倒多次未觸發，查表失重條件太嚴；錄 5 筆跌倒 + 5 筆日常動作後重訂 fall_thresh_lut（同步 fall_model.py）；蜂鳴器硬體仍未解決
- 給其他人的訊息或問題：Pull 後在 Vivado 重跑 scripts/create_project.tcl

## 2026-12-07  李緒威 / Claude Code
- 做了什麼：蜂鳴器不響排查。比對 11/30 hw_tests/buzzer 與 12/6 guardian_top：腳位（V15 / AR4）、極性、驅動方式相同，程式無誤；使用者以電池供電手碰 SIG 確認模組會響。新增 LD5 紅燈 = 蜂鳴器 SIG 輸出（同一暫存器驅動），方便分辨 FPGA 端或接線問題
- 改了哪些檔：rtl/top/guardian_top.v（led5_r_o）、constr/board_pynqz2.xdc（M15）、docs/PIN_MAP.md、docs/WIRING.md、docs/manual/02、rtl/buzzer/README.md
- 驗證：tb_lcd_buzzer PASS；build PASS WNS +0.849 ns、0 critical warning（final_bits/guardian_buzled_1207.bit）；尚未上板
- 沒做完 / 下一步：上板確認 LD5 紅燈與聲音；若紅燈閃但不響，查 SIG 是否在 AR4、共地、VCC
- 給其他人的訊息或問題：top 多一個輸出 led5_r_o；Pull 後在 Vivado 重跑 scripts/create_project.tcl

## 2026-12-09  李緒威 / Claude Code
- 做了什麼：錄跌倒實測資料（受測者 P 150 cm、B 185 cm，共 27 筆，data/trials/）；依資料改成方案 C：成人失重門檻 0.6→0.7 g、最短失重 50 ms、打開 25° 姿勢檢查（成人與老人模式都檢查，只有 SW1 不檢查）；運動模式不再使用。改動與原因詳見 docs/fall/TUNING_LOG.md
- 改了哪些檔：rtl/fall/fall_thresh_lut.v、rtl/top/guardian_top.v、tools/fall_model.py、tools/check_trials.py、sim/fall/tb_fall_thresh_lut.v、sim/fall/fall_vectors.mem、docs/fall/TUNING_LOG.md（新）、docs/fall/README.md、docs/TUNING.md、docs/manual/02、data/trials/
- 驗證：bit-exact 重放 23 筆有效資料：跌倒 8/10、日常 0/13 誤判（原查表 5/10、4/13）；tb_fall_thresh_lut、tb_fall_detect PASS；build PASS WNS +0.847 ns、0 critical warning（final_bits/guardian_planC2_1209.bit 已燒錄，老人模式也檢查姿勢）；上板手測待回報
- 沒做完 / 下一步：185 cm 兩筆向前跌仍漏判（姿勢角 6°、21°）；老人模式未驗證；scripts/capture.tcl 要改成 JTAG 3 MHz + 錄製中不讀板子（撞擊會造成 JTAG 讀取錯誤）；member-a 的 9bed529（LD5 紅燈）已一併合併
- 給其他人的訊息或問題：正式模式下手拿感測器甩不會觸發，要轉向 ≥ 25° 並靜止；展示請用 SW1

## 2026-12-10  李緒威 / Claude Code
- 做了什麼：錄受測者 C（167 cm）10 筆＋靜止，新增日常動作 adl_reach（放東西到與身高同高處，P/B/C）；三人合併 38 筆分析，發現 12/9 單一參考方向的姿勢檢查結果取決於存檔時間點（期望誤判 1.4/23）；依使用者選擇改成多參考方向姿勢檢查：失重前 1.0～2.5 s 的 6 個方向都要差 ≥ 30°。重放結果跌倒 11/15、日常 0/23（所有時間點）。詳見 docs/fall/TUNING_LOG.md、報告素材 docs/fall/REPORT_NOTES.md
- 改了哪些檔：rtl/fall/fall_detect.v、rtl/top/guardian_top.v、tools/fall_model.py、tools/check_trials.py、tools/gen_fall_vectors.py、tools/posture_report.py（新）、sim/fall/fall_vectors.mem、data/trials/（C 全部、adl_reach_*、heights.txt）、docs/fall/TUNING_LOG.md、docs/fall/REPORT_NOTES.md（新）、docs/TUNING.md、docs/manual/02、rtl/fall/README.md
- 驗證：tb_fall_detect PASS（11193 筆，另用實測資料向量也 PASS）、tb_fall_thresh_lut PASS；build PASS WNS +1.008 ns、0 critical warning（final_bits/guardian_multiref_1210.bit）；**尚未上板**（板子拔線）
- 沒做完 / 下一步：12/14 上午燒 guardian_multiref_1210.bit 上板確認，有問題退回 guardian_merged_1209.bit；scripts/capture.tcl 改成 JTAG 3 MHz、錄製中不讀板子；姿勢角門檻會隨感測器 g 值誤差漂移（已知限制，換感測器要重測）
- 給其他人的訊息或問題：正式模式下姿勢判斷改了：跌倒後手臂方向要和跌倒前 1～2.5 秒內的方向都差 30° 以上；展示請用 SW1。Pull 後在 Vivado 重跑 scripts/create_project.tcl

## 2026-12-13  李緒威 / Claude Code
- 做了什麼：成人、老人模式改用 2×5 身高內插查表（docs/fall/ArmGuardian_Fall_Detection_LUT_2x5_interp.xlsx，使用者決定照表原樣採用）；時間窗改成依模式與身高查表；老人 LFT 0.75 g。重放：成人 12/15、0/23（不變）；老人 12/15、3/23（躺下、用力坐下、舉手放物）。詳見 docs/fall/TUNING_LOG.md 2026-12-13
- 改了哪些檔：rtl/fall/fall_thresh_lut.v、tools/fall_model.py、sim/fall/tb_fall_thresh_lut.v、docs/fall/TUNING_LOG.md、docs/fall/README.md、docs/TUNING.md、docs/fall/ArmGuardian_Fall_Detection_LUT_2x5_interp.xlsx（新）
- 驗證：tb_fall_thresh_lut 7173 checks 0 errors；tb_fall_detect PASS（11193 筆、4 次跌倒）；build PASS WNS +0.976 ns、0 critical warning（final_bits/guardian_lut2x5_1213.bit）；**尚未上板**
- 沒做完 / 下一步：12/14 上板，老人模式加測躺下、坐下、伸手、走路；誤報太多可改備案（老人 LFT 0.70、ff_min 與時間窗同成人、只保留低 UFT：12/15、0/23）
- 給其他人的訊息或問題：手機 ? 查詢在成人 170 cm 會回 U1.75 W053；老人模式現在比成人敏感，展場坐下或躺下可能觸發詢問，按 BTN0 取消即可
