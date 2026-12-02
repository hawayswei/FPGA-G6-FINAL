# docs/agent-log — 各組員 AI agent 的交接紀錄

每個分支一個檔，**只寫自己分支的檔**，合併時才不會衝突。規則在 repo 根目錄 `CLAUDE.md` 的「Agent workflow」。

| 檔案 | 誰寫 |
|---|---|
| `member-a.md` | 整合者（李緒威）的 agent |
| `member-b.md` / `member-c.md` / `member-d.md` | 各組員的 agent |
| `REQUESTS.md` | 任何人：需要整合者改 `guardian_top.v`、`constr/`、`scripts/`、`ip/` 時寫在這裡 |

## 開工前讀

1. `REQUESTS.md`（有沒有自己要處理的需求）
2. 其他分支 log 的最後幾筆（別人在改什麼檔）

## 收工時在自己的 log 最下面加一筆（複製這段）

```
## YYYY-MM-DD  <誰> / <agent: Claude Code / ChatGPT / ...>
- 做了什麼：
- 改了哪些檔：
- 驗證：模擬 PASS / 合成 PASS / 上板測過 / 都沒有
- 沒做完 / 下一步：
- 給其他人的訊息或問題：
```

只往下加，不要改舊的紀錄，也不要改別人的檔。
