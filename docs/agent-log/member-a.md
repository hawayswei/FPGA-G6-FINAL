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
