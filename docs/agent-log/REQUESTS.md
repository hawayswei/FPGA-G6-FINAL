# REQUESTS — 給整合者的修改需求

需要改只有整合者能改的檔（`rtl/top/guardian_top.v`、`constr/*.xdc`、`scripts/`、`ip/`）時，在下面加一項。整合者處理後把狀態改成 `done` 並寫 commit。

| # | 日期 | 提出者（分支） | 要改的檔 | 需求內容 | 狀態 |
|---|---|---|---|---|---|
| 1 | 2026-12-02 | member-a | — | 範例：無 | done |
| 2 | 2026-12-02 | member-b | `rtl/top/guardian_top.v`、`rtl/fall/fall_detect.v`、`rtl/bluetooth/bt_cmd_parser.v`、`bt_msg_tx.v`、`tools/*.py` | 換成 5×3 查表 `fall_thresh_lut`，加藍牙查詢 `?`（見 `docs/fall/LUT_INTEGRATION_REQUEST.md`）。整合時模式編號改為沿用現有的 0 成人、1 老人、2 運動；刻度採 256 | done |
