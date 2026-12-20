# JumpCangjie（Jump倉頡）

macOS Input Method：用**英文字母**打倉頡碼，組字區／候選顯示**繁體中文**，再 commit 入應用程式。

專為 Jump Desktop 設計：Info.plist 宣告 `tsInputMethodCharacterRepertoireKey = ["Latn","Hani"]`（主打 Latn，**唔改**成淨 zh-Hant），等 Jump 較似當英文 layout 處理；Hani 兼顧 Electron／Cursor 等 Chromium client。本機 IME 仍做倉頡轉換。請繼續開住 **IMEGuard**。

## 點樣用（經 Jump）

1. Jump → **Switch Languages On** 可維持 **Remote Computer**
2. 喺遠端 Mac 選輸入法 **Jump倉頡**（唔好用系統「倉頡」）
3. 用英文鍵打倉頡碼，例如 `a`
4. 組字區會即時顯示中文候選（例如底線「日」），並彈出系統風格 **選字窗**（`IMKCandidates` 直欄捲動；每行顯示 `1 日`、`2 曰`…）
5. **Space** 或 **Return** → commit 高亮／第一個候選（只插入中文）
6. **1–9** 或撳選字窗 → commit 對應候選；上下鍵可換高亮
7. **Backspace** 刪碼；**Esc** 清空

煙霧測試：`a` → 見「1 日／2 曰／3 昌…」選字窗（prefix 候選）；Space → **日**

## Bundle

| 項目 | 值 |
|------|-----|
| 選單名 | Jump倉頡 |
| Bundle ID | `com.doswong.inputmethod.JumpCangjie` |
| Connection | `JumpCangjie_Connection` |
| Repertoire | **Latn** + Hani |
| 安裝位置 | `~/Library/Input Methods/JumpCangjie.app` |

## 建置／安裝

```bash
cd ~/JumpCangjie
python3 Scripts/rebuild_dict.py   # 可選：重產 cj.json
./Scripts/build.sh
./Scripts/install.sh
```

之後若選單未出現，可能要登出再登入，或按桌面 `Jump倉頡-啟用步驟.txt` 手動加入輸入來源。

## 字典（選字資料）

- 來源：OpenVanilla `cj.cin`（主）＋ Rime `cangjie5.base`（補）
- 打包：`Resources/cj.json`（約 2.4 萬碼／2.6 萬字映射）
- Lookup：**exact + prefix**（打 `a` 會列出碼以 `a` 開頭嘅字；顯示上限 50）
- Fallback：`a→日`、`b→月`；JSON 缺失時可 runtime parse `cj.cin`

## 原始碼

- `Sources/main.swift` — IMKServer
- `Sources/JumpCangjieInputController.swift` — 組字／選字窗（`IMKCandidates`）／commit
- `Sources/CangjieDictionary.swift` — 選字資料／prefix lookup
- `Sources/JumpCangjieDebug.swift` — 預設關閉嘅 debug 日誌開關

## 日誌

預設**唔寫** `~/Library/Logs/JumpCangjie.log`，亦**唔**把打字碼、候選、已輸入文字寫入 NSLog／os_log。

要開 debug 日誌，用以下其中一種方法，然後重開 Jump倉頡：

- 環境變數：`JUMPCANGJIE_DEBUG=1`
- 或建立標記檔：`~/.config/jumpcangjie/debug`

開咗之後先會寫 log 檔；關掉標記／環境變數後，預設路徑唔再建立或寫入打字內容。

## v8

- 打字日誌預設關閉；只有 `JUMPCANGJIE_DEBUG=1` 或 `~/.config/jumpcangjie/debug` 先開 debug
- `Scripts/smoke_dict.sh` 唔再要求 log 檔存在

## v7

- 選字單顯示 **1–9 編號**（`1 日`、`2 曰`…）；commit 只插入中文
- 1–9／Space／Return 行為不變

## v5

- 已更新倉頡**選字資料／詞庫**（OV + Rime base）
- Prefix 選字（似系統倉頡漸進候選）
- 保留 v4 選字窗 + v3 Electron／phantom-Cmd／Latn+Hani

## License

This project is licensed under the GNU General Public License v3.0. See LICENSE.

Third-party dictionary notices are in NOTICE.
