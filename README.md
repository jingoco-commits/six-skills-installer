# 六大 AI 技能一鍵安裝包（six-skills-installer）

貼上一行指令，直接從 6 個官方上游儲存庫拉取最新版本的 AI 技能（目前合計 **67 個 skills**），並自動安裝成各大 AI 寫碼工具可直接識別的格式。

- **零額外環境依賴**：Windows 只需內建 PowerShell 5.1+（免裝 git / Node / Python），macOS / Linux 只需內建 `bash` + `curl` + `tar`。
- **多工具通用**：同時支援 Google Antigravity、Claude Code、Cursor、OpenAI Codex CLI、Gemini CLI、GitHub Copilot、Windsurf 與 `.agents/skills/`。
- **可安全更新與移除**：透過 `.six-skills-installed` 追蹤本安裝包管理的項目，更新與移除時**絕不誤刪**你原本自訂的 skills 或 plugins。

---

## 一鍵安裝

### Windows（PowerShell）

```powershell
irm https://raw.githubusercontent.com/jingoco-commits/six-skills-installer/main/install.ps1 | iex
```

### macOS / Linux（Terminal）

```bash
curl -fsSL https://raw.githubusercontent.com/jingoco-commits/six-skills-installer/main/install.sh | bash
```

> 預設會自動偵測你電腦上已安裝的 AI 工具作為預設勾選提示，直接按 `Enter` 即可開始安裝；也可以輸入編號、工具名稱（逗號分隔）或 `all` 一次裝給所有工具。

---

## 包含的六大技能包

| 代號（`--only`） | 名稱 | 上游來源 | 技能數 | 強項 |
|---|---|---|---:|---|
| `ui-ux-pro-max` | UI/UX Pro Max | [nextlevelbuilder/ui-ux-pro-max-skill](https://github.com/nextlevelbuilder/ui-ux-pro-max-skill) | 7 | 80 種可搜尋 UI 風格、194 組配色、字體配對、設計系統與 UX 指南 |
| `anthropic-skills` | Anthropic 官方技能 | [anthropics/skills](https://github.com/anthropics/skills) | 16 | Word / Excel / PPT / PDF 文件處理 + 前端設計、MCP 開發、Skill 建立等 |
| `karpathy-guidelines` | Andrej Karpathy Guidelines | [forrestchang/andrej-karpathy-skills](https://github.com/forrestchang/andrej-karpathy-skills) | 1 | 寫程式四大防呆原則：先思考、求簡、精準修改、目標導向驗證 |
| `superpowers` | Superpowers | [obra/superpowers](https://github.com/obra/superpowers) | 15 | Brainstorming、寫計畫、TDD、系統性除錯、完成前驗證（含 Antigravity hook） |
| `mattpocock-skills` | Matt Pocock Engineering Skills | [mattpocock/skills](https://github.com/mattpocock/skills) | 27 | `grill-me` / `grill-with-docs`、Spec 與 Ticket 流程、Code Review、領域建模等 |
| `impeccable` | Impeccable | [pbakaus/impeccable](https://github.com/pbakaus/impeccable) | 1（24 指令） | 前端設計打磨、UX `critique`、品質 `audit` 與反模式偵測 |

> Antigravity 全域安裝時會將這 6 組整理成 **7 個原生外掛**（Anthropic 官方技能依上游結構分為 `document-skills` 與 `example-skills`），可直接在外掛頁面逐一開關管理。

---

## 支援的 AI 工具與安裝路徑

| 工具代號（`--tool`） | 工具名稱 | 全域安裝路徑（預設） | 專案安裝路徑（`--project`） |
|---|---|---|---|
| `antigravity` | Google Antigravity | `~/.gemini/config/plugins/`（7 個完整外掛） | `.agents/skills/` |
| `claude` | Claude Code | `~/.claude/skills/` | `.claude/skills/` |
| `cursor` | Cursor | `~/.cursor/skills/` | `.cursor/skills/` |
| `codex` | OpenAI Codex CLI | `~/.agents/skills/` | `.agents/skills/` |
| `gemini` | Gemini CLI | `~/.gemini/skills/` | `.gemini/skills/` |
| `copilot` | GitHub Copilot | `~/.copilot/skills/` | `.github/skills/` |
| `windsurf` | Windsurf | `~/.codeium/windsurf/skills/` | `.windsurf/skills/` |
| `universal` | Universal 標準路徑 | `~/.agents/skills/` | `.agents/skills/` |

---

## 進階用法

### 1. 指定工具（免互動）

**Windows PowerShell：**
```powershell
$env:SIX_SKILLS_TOOLS = "antigravity,claude,cursor"; irm https://raw.githubusercontent.com/jingoco-commits/six-skills-installer/main/install.ps1 | iex
```

**macOS / Linux：**
```bash
curl -fsSL https://raw.githubusercontent.com/jingoco-commits/six-skills-installer/main/install.sh | bash -s -- --tool antigravity,claude,cursor
```

### 2. 只安裝或更新其中幾組技能（`--only`）

```powershell
# Windows PowerShell
$env:SIX_SKILLS_TOOLS = "antigravity"; $env:SIX_SKILLS_ONLY = "mattpocock-skills,superpowers"; irm https://raw.githubusercontent.com/jingoco-commits/six-skills-installer/main/install.ps1 | iex
```

```bash
# macOS / Linux
curl -fsSL https://raw.githubusercontent.com/jingoco-commits/six-skills-installer/main/install.sh | bash -s -- --tool antigravity --only mattpocock-skills,superpowers
```

### 3. 安裝到目前專案資料夾（`--project`）

```powershell
# Windows PowerShell
$env:SIX_SKILLS_TOOLS = "claude,cursor"; $env:SIX_SKILLS_SCOPE = "project"; irm https://raw.githubusercontent.com/jingoco-commits/six-skills-installer/main/install.ps1 | iex
```

```bash
# macOS / Linux
curl -fsSL https://raw.githubusercontent.com/jingoco-commits/six-skills-installer/main/install.sh | bash -s -- --tool claude,cursor --project
```

### 4. 預覽安裝動作（`--dry-run`）或查看清單（`--list`）

```bash
curl -fsSL https://raw.githubusercontent.com/jingoco-commits/six-skills-installer/main/install.sh | bash -s -- --list
curl -fsSL https://raw.githubusercontent.com/jingoco-commits/six-skills-installer/main/install.sh | bash -s -- --tool all --dry-run
```

### 5. 更新與安全移除（`--uninstall`）

- **更新**：直接重新執行同一行安裝指令即可拉取上游最新版，並自動清理該技能包上游已移除的舊技能。
- **移除**：

```powershell
# Windows PowerShell（移除所有由本腳本安裝的技能，保留自訂技能）
$env:SIX_SKILLS_TOOLS = "antigravity,claude"; $env:SIX_SKILLS_UNINSTALL = "1"; irm https://raw.githubusercontent.com/jingoco-commits/six-skills-installer/main/install.ps1 | iex
```

```bash
# macOS / Linux
curl -fsSL https://raw.githubusercontent.com/jingoco-commits/six-skills-installer/main/install.sh | bash -s -- --tool antigravity,claude --uninstall
```

> 若搭配 `--only` 使用移除，只會移除指定技能包，其餘技能包與自訂項目皆會完整保留。

---

## 本機執行參數（clone 後使用）

| 功能 | `install.ps1` | `install.sh` | 對應環境變數 |
|---|---|---|---|
| 指定工具 | `-Tools antigravity,claude` | `--tool antigravity,claude` | `SIX_SKILLS_TOOLS` |
| 指定技能包 | `-Only superpowers` | `--only superpowers` | `SIX_SKILLS_ONLY` |
| 專案範圍 | `-Project` | `--project` | `SIX_SKILLS_SCOPE=project` |
| 預覽模式 | `-DryRun` | `--dry-run` | `SIX_SKILLS_DRY_RUN=1` |
| 列出技能包 | `-List` | `--list` | `SIX_SKILLS_LIST=1` |
| 安全移除 | `-Uninstall` | `--uninstall` | `SIX_SKILLS_UNINSTALL=1` |
| 免互動確認 | `-Yes` | `-y` / `--yes` | `SIX_SKILLS_YES=1` |

---

## 補充說明

- **Antigravity 外掛管理**：安裝後重開或重新整理 Antigravity，即可在 Plugins 頁面看到並個別開關 7 個外掛。本腳本不會修改 `~/.gemini/config/config.json`。
- **Python 3（選用）**：`ui-ux-pro-max` 內附的設計系統搜尋腳本需要本機安裝 Python 3。
- **Claude Code / Cursor 的進階 Hook（選用）**：若想在 Claude Code 或 Cursor 啟用 Impeccable 原生編輯自動檢查 hook，安裝完畢後可另行執行 `npx impeccable install`。

---

## 測試與持續整合

本 repo 內建：
- `tests/test-installer.ps1`：離線靜態檢查（PowerShell 5.1 語法與純 ASCII、Shell/TSV LF 換行、範本 JSON 驗證）與使用模擬壓縮包的完整安裝／更新／保留自訂技能／選擇性移除端對端測試。
- `.github/workflows/verify-upstream.yml`：每週自動在 Ubuntu 與 Windows 上實測直連 6 個官方上游 repo，提早偵測上游目錄變動。

---

## 致謝與授權

本 repo 本身的安裝腳本、清單與外掛中繼範本採用 [MIT License](LICENSE)。  
安裝時拉取的六大上游技能專案各自保留其原始作者版權與授權條款：

- [nextlevelbuilder/ui-ux-pro-max-skill](https://github.com/nextlevelbuilder/ui-ux-pro-max-skill)
- [anthropics/skills](https://github.com/anthropics/skills)
- [forrestchang/andrej-karpathy-skills](https://github.com/forrestchang/andrej-karpathy-skills)
- [obra/superpowers](https://github.com/obra/superpowers)
- [mattpocock/skills](https://github.com/mattpocock/skills)
- [pbakaus/impeccable](https://github.com/pbakaus/impeccable)
