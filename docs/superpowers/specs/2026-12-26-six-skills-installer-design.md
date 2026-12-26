# 六大 AI 技能一鍵安裝包（`six-skills-installer`）設計規格

- **Repository**: `jingoco-commits/six-skills-installer`
- **Default Branch**: `main`
- **Status**: Approved
- **Date**: 2026-12-26

## 1. 目的與背景

讓任何使用者在 Windows（PowerShell 5.1+）或 macOS / Linux（`bash` + `curl` + `tar`）上，只需從 GitHub README 複製貼上一行指令，即可從 6 個官方上游儲存庫即時拉取最新版本，並自動轉換為各大 AI 寫碼工具可直接識別的格式，省去逐一尋找 repo、搬移資料夾與手動轉換目錄結構的麻煩。

## 2. 目標、非目標與防雷原則

### 目標
1. 一行指令安裝與更新全部 6 大技能包（目前合計 67 個 skills）：
   - `ui-ux-pro-max` — `nextlevelbuilder/ui-ux-pro-max-skill`（7 skills）
   - `anthropic-skills` — `anthropics/skills`（16 skills；Antigravity 下分為 `document-skills` 4 個與 `example-skills` 12 個）
   - `karpathy-guidelines` — `forrestchang/andrej-karpathy-skills`（1 skill）
   - `superpowers` — `obra/superpowers`（15 skills + Antigravity `SessionStart` hook）
   - `mattpocock-skills` — `mattpocock/skills`（27 skills，自動攤平 `engineering/` 與 `productivity/`）
   - `impeccable` — `pbakaus/impeccable`（1 skill / 24 指令，依目標工具取上游對應預建目錄）
2. 多工具通用：Google Antigravity、Claude Code、Cursor、OpenAI Codex CLI、Gemini CLI、GitHub Copilot、Windsurf 與 Universal `.agents/skills/`。
3. 零額外環境依賴：Windows 僅需 PowerShell 5.1+（純 ASCII，避免 Big5/CP950 編碼問題）；macOS / Linux 僅需 `bash` + `curl` + `tar`。
4. 可重複執行更新與安全移除（`--uninstall` / `-Uninstall`）。

### 非目標
- 不在 repo 內鏡像或重散佈 6 個上游專案原始碼。
- 不修改各工具的私有設定檔（如 Antigravity 的 `~/.gemini/config/config.json`）。
- 不自動執行各上游的 `npx` 互動安裝器（僅在結束摘要提示）。

### 防雷原則
- `curl ... | bash` 透過管線執行時，互動輸入必須從 `/dev/tty` 讀取，無 tty 時安全退回自動偵測結果或 `universal`。
- 透過動態掃描含 `SKILL.md` 的目錄避免上游新增技能時漏裝。
- 透過 `<target>/.six-skills-installed`（每行 `<pack_id>:<dir_name>`）追蹤本安裝包管理的項目，更新與移除時**絕不誤刪**使用者自訂的 skills 或 plugins。
- 指定 `--only` / `-Only` 時，僅異動指定 `<pack_id>` 的項目，保留其他已安裝技能包。

## 3. 評估過的方案與選擇

- **方案 A（採用）**：輕量跨平台腳本直連 6 個上游 + 共用 `sources.tsv` + Antigravity 範本。永遠拉取真正上游最新版、零 Node 依賴、repo 輕量無授權重散佈負擔。
- **方案 B（未採用）**：GitHub Actions 定期同步鏡像 repo。安裝快，但 repo 約 24 MB 起跳、需維護第三方授權且有同步時間差。
- **方案 C（未採用）**：`npx` Node CLI。跨平台同一行指令，但要求每位使用者先安裝 Node.js。

## 4. 支援的工具與安裝路徑

| 工具代號 | 工具名稱 | 全域安裝路徑（預設） | 專案安裝路徑（`--project`） |
|---|---|---|---|
| `antigravity` | Google Antigravity | `~/.gemini/config/plugins/`（7 個完整外掛） | `.agents/skills/`（攤平標準 skills） |
| `claude` | Claude Code | `~/.claude/skills/` | `.claude/skills/` |
| `cursor` | Cursor | `~/.cursor/skills/` | `.cursor/skills/` |
| `codex` | OpenAI Codex CLI | `~/.agents/skills/` | `.agents/skills/` |
| `gemini` | Gemini CLI | `~/.gemini/skills/` | `.gemini/skills/` |
| `copilot` | GitHub Copilot | `~/.copilot/skills/` | `.github/skills/` |
| `windsurf` | Windsurf | `~/.codeium/windsurf/skills/` | `.windsurf/skills/` |
| `universal` | Universal 標準路徑 | `~/.agents/skills/` | `.agents/skills/` |

## 5. 上游擷取模式（`sources.tsv`）

`sources.tsv` 使用 LF 換行與 Tab 分隔（8 欄）：
`id`, `display_name`, `repo`, `branch`, `mode`, `source_path`, `antigravity_plugin`, `filter_list`

五種擷取模式：
- `skills_dirs`：依 `|` 分隔候選路徑取第一個存在目錄，複製其下所有含 `SKILL.md` 的直接子目錄。
- `anthropic_split`：在 `antigravity_plugins` 模式下依 `filter_list` 拆分為 `document-skills` 與 `example-skills`；在 `flat_skills` 模式下直接攤平安裝。
- `superpowers_plugin`：在 `antigravity_plugins` 模式下複製整個 repo（排除 `.git`、`.github`、`tests`、`node_modules`）並套用 `templates/antigravity/superpowers/` 內的 `plugin.json`、`hooks.json`、`hooks/session-start-jetski.sh`；在 `flat_skills` 模式下複製 `skills/` 下含 `SKILL.md` 的直接子目錄。
- `recursive_skills`：遞迴搜尋 `source_path` 下所有 `SKILL.md`（排除隱藏目錄），以其父目錄名稱攤平安裝。
- `impeccable_tool`：依目標工具挑選預建目錄（`antigravity -> .agent/skills/impeccable`、`claude -> .claude/skills/impeccable`、`cursor -> .cursor/skills/impeccable`、`gemini -> .gemini/skills/impeccable`、`copilot -> .github/skills/impeccable`，其餘預設 `.agents/skills/impeccable`，並依序 fallback 至 `.agents/skills/impeccable`、`.claude/skills/impeccable`）。

## 6. 遠端自舉與驗證

- 當腳本透過 `irm ... | iex` 或 `curl ... | bash` 執行且本機無 `sources.tsv` 與 `templates/` 時，自動下載 `https://github.com/<repo>/archive/refs/heads/<ref>.zip`（Windows）或 `.tar.gz`（macOS/Linux）至暫存目錄以取得清單與範本。
- 單次執行內快取上游壓縮包解壓結果，多工具安裝僅下載各上游一次。
- GitHub Actions（`.github/workflows/verify-upstream.yml`）每週排程與 push/PR 時於 Ubuntu 與 Windows 實測直連上游安裝與安全移除。
