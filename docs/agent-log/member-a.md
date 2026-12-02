# member-a agent log

## 2026-12-02  李緒威 / Claude Code
- 做了什麼：GY-521 整合進 guardian_top（取代 ACL2）；建立 build.tcl；修 capture.tcl 觸發；建立 agent 規則與 agent-log
- 改了哪些檔：rtl/accel/acl_gy521.v 等、rtl/top/guardian_top.v、constr/gy521.xdc（刪 acl2.xdc）、scripts/build.tcl、scripts/capture.tcl、docs/manual/02、03、CLAUDE.md、docs/AI_RULES.md
- 驗證：tb_acl_gy521 PASS；實作 WNS +1.616 ns；上板 ILA 靜止 1.05-1.10 g
- 沒做完 / 下一步：錄跌倒資料，用 docs/fall Excel 參數驗證後再改 fall_param_lut.v
- 給其他人的訊息或問題：Pull 後在 Vivado 執行一次 scripts/create_project.tcl
