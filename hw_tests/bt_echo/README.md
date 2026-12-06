# hw_tests/bt_echo：藍牙模組與 Pmod A 腳位測試

不屬於 `guardian_top`。用來確認藍牙模組、手機和 FPGA 腳位是否互通（9600 8N1）。

| 位置 | FPGA TX | FPGA RX | 手機每秒收到 |
|---|---|---|---|
| Pmod A 下排（pin 9–12，主專案用） | W18 | W19 | `BOT n` |
| Pmod A 上排（pin 3–6，Lab 4 用） | Y16 | Y17 | `TOP n` |

- 手機送任何字元，FPGA 會原樣送回；下排收到時 LD1 亮 0.2 秒，上排收到時 LD2 亮。
- LD0 每秒閃一次，代表程式在跑；LD3 = BTN3（重置）。
- 建置：`D:/Xilinx/Vivado/2019.2/bin/vivado.bat -mode batch -source hw_tests/bt_echo/build.tcl`，輸出 `build/bt_echo_test/bt_echo_test.bit`。

判讀：手機看到哪一排的文字，模組就接在那一排；兩排都沒有文字時，問題在模組到手機之間（模組燈號、App 連到的裝置），不在 FPGA。
