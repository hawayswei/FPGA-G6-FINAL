# 2026-12-10 跌倒判斷分析：程式與結果

這個資料夾放 12/10 決定「多參考方向姿勢檢查（30°）」時用的分析程式和全部輸出，
組員可以直接打開 `results/` 的 CSV（Excel 可開），或重跑 `scripts/`。
結論和說明在 `../TUNING_LOG.md`（2026-12-10 一節）和 `../REPORT_NOTES.md`。

資料：`data/trials/` 的 38 筆有效實測（跌倒 15、日常 23；受測者 P 150 cm、B 185 cm、C 167 cm），
備註在 `data/trials/heights.txt`。排除 `static_*`、`fall_front_P_01`、`adl_sit_P_01/02`。

> 注意：`results/` 是 12/10 決定多參考設計時的快照，成人撞擊門檻還是依身高查表（2.65～3.15 g）。
> 同日稍後成人 UFT 改成 1.80 g（TUNING_LOG「2026-12-10（二）」），重跑 `posture_report.py` 會得到 12/15、0/23。

## 名詞

| 名詞 | 意思 |
|---|---|
| 單一參考（single ref） | 12/9 的設計：每 1 秒存一次重力方向，失重時拿 1～2 秒前那一筆當參考，角度門檻 25° |
| 多參考（multi-ref） | 12/10 的設計：每 0.25 秒存一次，和失重前 1.0～2.5 秒的 6 筆都比，全部差 ≥ 30° 才算跌倒 |
| 時間點（phase） | 參考方向是在哪一刻存的。板子上由上次重置或判斷的時間決定，和動作無關，所以每一種都跑 |
| P(FALL) | 在所有時間點中，被判成跌倒的比例（1 = 一定觸發，0 = 一定不觸發） |
| expected miss／expected false alarm | 跌倒的 (1 − P) 總和、日常動作的 P 總和，也就是平均漏判數和誤判數 |
| hw 角 | 硬體看到的角度 acos(dot ÷ 65536)，假設重力剛好 1 g |
| 幾何角（geo） | 真正的夾角 acos(dot ÷ (\|r\|·\|a\|)) |
| LFT／UFT／ff_min | 失重門檻／撞擊門檻／失重最短持續筆數（1 筆 = 10 ms） |

## results/（CSV 給 Excel，TXT 是同一支程式的文字輸出）

| 檔案 | 內容 | 重點 |
|---|---|---|
| `posture_report_current.csv` | **目前設計**每一筆的特徵與判斷：峰值、失重時間、錄製時板子有沒有觸發、新舊設計的 P(FALL)、hw 角、幾何角、EVAL 時的 g 值 | 新設計：跌倒 11/15、日常 0/23；12/9 設計：11/15、期望誤判 1.43/23 |
| `single_ref_phase_trials.csv` | 12/9 設計，每筆在 100 個時間點下的角度範圍和 P(FALL)（門檻 20/22/24/25/28/30°） | `adl_sit_B_01` 25° 時 0.73、`adl_reach_P_01` 0.43、`adl_jump_P_01` 0.27 |
| `single_ref_phase_summary.csv` | 上表的期望漏判／誤判，依角度門檻 | 25°：漏 3.99、誤判 1.43；30°：漏 4.00、誤判 0.72 |
| `single_ref_grid.csv` | 12/9 設計（時間點 0）的網格掃描：LFT 0.6/0.7/0.8 g × ff_min（查表/5/8）× UFT 偏移（−1.0～+1.0 g）× 姿勢（關/15～30°），共 567 組，含漏判、誤判的檔名 | UFT 偏移 −1.0～+0.5 g 結果幾乎不變，撞擊門檻沒有調整的依據 |
| `single_ref_grid_trials.csv` | 12/9 設計（時間點 0）每筆的結果和 EVAL 時的角度／bad 數，另附 UFT 1.8 g 時的值 | — |
| `single_ref_grid.txt` | 上面兩個 CSV 加上第 4～6 節：只改角度、只改 UFT、全身高同一個 UFT | — |
| `ref_strategy.csv` | 參考方向取法的原型比較：固定取 D 筆前（P = 1/25/50、D = 50～250）與多參考（各種時間範圍） | 多參考 1.0～2.5 s、30°：期望誤判 0，日常最大 23.6° |
| `geometric_angle.csv` | 目前設計下，每筆走到 EVAL 的 hw 角、幾何角、g 值 | 日常最大：hw 23.4°／幾何 18.1°；g 值 0.95～1.05 會讓 30° 的實際門檻在約 16°～38° 之間（已知限制） |

注意：
- `ref_strategy` 中「多參考」那幾行的漏判多算 1 筆（`fall_back_P_01`）。這筆撞擊前只錄到 0.65 秒，
  原型找不到參考方向；硬體遇到全 0 的參考會讓它通過，所以實際設計是 11/15。
- `single_ref_grid` 只用時間點 0，例如 plan C 在這裡顯示誤判 1/23（`adl_reach_P_01`）。
  考慮所有時間點的期望值要看 `single_ref_phase_*`。

## scripts/

在 repo 根目錄執行（需要 Python 3，只用標準函式庫）：

    python docs/fall/analysis_1210/scripts/single_ref_phase.py  > docs/fall/analysis_1210/results/single_ref_phase.txt
    python docs/fall/analysis_1210/scripts/single_ref_grid.py   > docs/fall/analysis_1210/results/single_ref_grid.txt     (約 2 分鐘)
    python docs/fall/analysis_1210/scripts/ref_strategy.py      > docs/fall/analysis_1210/results/ref_strategy.txt
    python docs/fall/analysis_1210/scripts/geometric_angle.py   > docs/fall/analysis_1210/results/geometric_angle.txt
    python tools/posture_report.py --csv docs/fall/analysis_1210/results/posture_report_current.csv
    python docs/fall/analysis_1210/scripts/trial_stats.py . data/trials/fall_left_C_01.csv --height 167 --timeline

| 程式 | 用的模型 | 說明 |
|---|---|---|
| `_common.py` | — | 共用：讀資料、身高、排除清單、寫 CSV |
| `old_model/fall_model.py` | 12/9 設計（commit `bf8c5b8` 的 `tools/fall_model.py`） | 重現單一參考的結果用，不要改 |
| `single_ref_phase.py` | 12/9 | 時間點掃描 |
| `single_ref_grid.py` | 12/9 | 門檻網格掃描 |
| `ref_strategy.py` | 12/9 狀態機＋原型參考取法 | 選新設計用 |
| `geometric_angle.py` | 目前（`tools/fall_model.py`） | hw 角 vs 幾何角 |
| `trial_stats.py` | 目前 | 每錄完一筆就跑的快速檢查：峰值、失重時間、姿勢角、每秒 min/max 時間軸、板子旗標 |

之後新增實測資料：把 CSV 放進 `data/trials/`、在 `heights.txt` 加一行，再重跑上面的指令即可。
