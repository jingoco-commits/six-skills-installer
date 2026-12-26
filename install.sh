#!/usr/bin/env bash
# Multi-tool one-click installer for the Six AI Skills bundle.
# Compatible with macOS bash 3.2+ and Linux bash. Zero external deps (bash, curl, tar).
# Source: https://github.com/jingoco-commits/six-skills-installer

set -euo pipefail

TOOLS="${SIX_SKILLS_TOOLS:-}"
ONLY="${SIX_SKILLS_ONLY:-}"
SCOPE="${SIX_SKILLS_SCOPE:-global}"
DRY_RUN="${SIX_SKILLS_DRY_RUN:-0}"
LIST_ONLY="${SIX_SKILLS_LIST:-0}"
UNINSTALL="${SIX_SKILLS_UNINSTALL:-0}"
ASSUME_YES="${SIX_SKILLS_YES:-0}"
REPO="${SIX_SKILLS_REPO:-jingoco-commits/six-skills-installer}"
REF="${SIX_SKILLS_REF:-main}"
HOME_DIR="${SIX_SKILLS_HOME:-$HOME}"
WORK_DIR="${SIX_SKILLS_WORKDIR:-$(pwd)}"
ARCHIVE_BASE="${SIX_SKILLS_ARCHIVE_BASE:-}"

MANIFEST_FILE=".six-skills-installed"
ALL_TOOLS="antigravity claude cursor codex gemini copilot windsurf universal"

usage() {
  cat <<'EOF'
Usage: install.sh [options]

Options:
  --tool <list|all>     Comma-separated tools (antigravity,claude,cursor,codex,gemini,copilot,windsurf,universal,all)
  --only <packs>        Comma-separated pack IDs to install/update/uninstall
  --project             Install into project-local directories under current directory
  --dry-run             Show planned actions without modifying files
  --list                List available skill packs and exit
  --uninstall           Remove only items tracked by this installer
  -y, --yes             Non-interactive mode (accept auto-detected defaults)
  --repo <owner/repo>   Override installer source repo
  --ref <branch>        Override installer source branch
  --home <dir>          Override home directory
  --workdir <dir>       Override working directory for --project
  --archive-base <dir>  Use local directory or base URL for upstream archives
  -h, --help            Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tool|--tools) TOOLS="$2"; shift 2 ;;
    --only) ONLY="$2"; shift 2 ;;
    --project) SCOPE="project"; shift ;;
    --dry-run) DRY_RUN="1"; shift ;;
    --list) LIST_ONLY="1"; shift ;;
    --uninstall) UNINSTALL="1"; shift ;;
    -y|--yes) ASSUME_YES="1"; shift ;;
    --repo) REPO="$2"; shift 2 ;;
    --ref) REF="$2"; shift 2 ;;
    --home) HOME_DIR="$2"; shift 2 ;;
    --workdir) WORK_DIR="$2"; shift 2 ;;
    --archive-base) ARCHIVE_BASE="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "[ERR]  Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
done

info() { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
ok()   { printf '[OK]   %s\n' "$*"; }
die()  { printf '[ERR]  %s\n' "$*" >&2; exit 1; }

to_lower() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
}

trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

contains_word() {
  local needle="$1"
  shift
  local item
  for item in "$@"; do
    if [[ "$item" == "$needle" ]]; then
      return 0
    fi
  done
  return 1
}

contains_csv() {
  local needle="$1"
  local csv="$2"
  local old_ifs="$IFS"
  IFS=','
  set -f
  local part
  for part in $csv; do
    part="$(trim "$part")"
    if [[ "$part" == "$needle" ]]; then
      set +f
      IFS="$old_ifs"
      return 0
    fi
  done
  set +f
  IFS="$old_ifs"
  return 1
}

TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/six-skills.XXXXXX")"
cleanup() {
  if [[ -n "${TMP_ROOT:-}" && -d "$TMP_ROOT" ]]; then
    rm -rf "$TMP_ROOT"
  fi
}
trap cleanup EXIT

extract_tar_root() {
  local tar_path="$1"
  local dest_dir="$2"
  rm -rf "$dest_dir"
  mkdir -p "$dest_dir"
  tar -xzf "$tar_path" -C "$dest_dir"
  local first_dir=""
  local count=0
  local entry
  for entry in "$dest_dir"/*; do
    if [[ -d "$entry" ]]; then
      first_dir="$entry"
      count=$((count + 1))
    fi
  done
  if [[ "$count" -eq 1 && -n "$first_dir" ]]; then
    printf '%s\n' "$first_dir"
  else
    printf '%s\n' "$dest_dir"
  fi
}

fetch_repo_root() {
  local repo_slug="$1"
  local branch="$2"
  local cache_dir="$3"
  local base="$4"
  local safe_key="${repo_slug/\//__}"
  local root_file="${cache_dir}/${safe_key}.root"

  if [[ -f "$root_file" ]]; then
    local cached
    cached="$(cat "$root_file")"
    if [[ -n "$cached" && -d "$cached" ]]; then
      printf '%s\n' "$cached"
      return 0
    fi
  fi

  mkdir -p "$cache_dir"
  local tar_path="${cache_dir}/${safe_key}.tar.gz"
  local extract_dir="${cache_dir}/${safe_key}_src"

  if [[ -n "$base" ]]; then
    if [[ -d "$base" ]]; then
      if [[ -f "${base}/${safe_key}.tar.gz" ]]; then
        cp "${base}/${safe_key}.tar.gz" "$tar_path"
      elif [[ -f "${base}/${safe_key}-${branch}.tar.gz" ]]; then
        cp "${base}/${safe_key}-${branch}.tar.gz" "$tar_path"
      else
        die "Local archive not found for ${repo_slug} in ${base} (expected ${safe_key}.tar.gz)"
      fi
    else
      local trimmed="${base%/}"
      info "Downloading ${repo_slug} from ${trimmed}/${safe_key}.tar.gz ..." >&2
      curl -fsSL "${trimmed}/${safe_key}.tar.gz" -o "$tar_path"
    fi
  else
    local url="https://github.com/${repo_slug}/archive/refs/heads/${branch}.tar.gz"
    info "Downloading ${repo_slug} (${branch}) ..." >&2
    curl -fsSL "$url" -o "$tar_path"
  fi

  local root_path
  root_path="$(extract_tar_root "$tar_path" "$extract_dir")"
  printf '%s' "$root_path" > "$root_file"
  printf '%s\n' "$root_path"
}

resolve_asset_root() {
  local script_path="${BASH_SOURCE[0]:-}"
  if [[ -n "$script_path" && -f "$script_path" ]]; then
    local script_dir
    script_dir="$(cd "$(dirname "$script_path")" && pwd)"
    if [[ -f "${script_dir}/sources.tsv" && -d "${script_dir}/templates" ]]; then
      printf '%s\n' "$script_dir"
      return 0
    fi
  fi
  info "Bootstrapping manifest and templates from ${REPO} (${REF}) ..." >&2
  fetch_repo_root "$REPO" "$REF" "${TMP_ROOT}/self" ""
}

tool_format() {
  local tool_id="$1"
  if [[ "$SCOPE" == "project" ]]; then
    printf 'flat_skills'
  elif [[ "$tool_id" == "antigravity" ]]; then
    printf 'antigravity_plugins'
  else
    printf 'flat_skills'
  fi
}

tool_path() {
  local tool_id="$1"
  if [[ "$SCOPE" == "project" ]]; then
    case "$tool_id" in
      antigravity) printf '%s/.agents/skills' "$WORK_DIR" ;;
      claude)      printf '%s/.claude/skills' "$WORK_DIR" ;;
      cursor)      printf '%s/.cursor/skills' "$WORK_DIR" ;;
      codex)       printf '%s/.agents/skills' "$WORK_DIR" ;;
      gemini)      printf '%s/.gemini/skills' "$WORK_DIR" ;;
      copilot)     printf '%s/.github/skills' "$WORK_DIR" ;;
      windsurf)    printf '%s/.windsurf/skills' "$WORK_DIR" ;;
      universal)   printf '%s/.agents/skills' "$WORK_DIR" ;;
      *) die "Unknown tool: ${tool_id}" ;;
    esac
  else
    case "$tool_id" in
      antigravity) printf '%s/.gemini/config/plugins' "$HOME_DIR" ;;
      claude)      printf '%s/.claude/skills' "$HOME_DIR" ;;
      cursor)      printf '%s/.cursor/skills' "$HOME_DIR" ;;
      codex)       printf '%s/.agents/skills' "$HOME_DIR" ;;
      gemini)      printf '%s/.gemini/skills' "$HOME_DIR" ;;
      copilot)     printf '%s/.copilot/skills' "$HOME_DIR" ;;
      windsurf)    printf '%s/.codeium/windsurf/skills' "$HOME_DIR" ;;
      universal)   printf '%s/.agents/skills' "$HOME_DIR" ;;
      *) die "Unknown tool: ${tool_id}" ;;
    esac
  fi
}

detect_tools() {
  local found=""
  [[ -d "${HOME_DIR}/.gemini/config" ]] && found="${found} antigravity"
  [[ -d "${HOME_DIR}/.claude" ]] && found="${found} claude"
  [[ -d "${HOME_DIR}/.cursor" ]] && found="${found} cursor"
  [[ -d "${HOME_DIR}/.codex" || -d "${HOME_DIR}/.agents" ]] && found="${found} codex"
  [[ -d "${HOME_DIR}/.gemini" ]] && found="${found} gemini"
  [[ -d "${HOME_DIR}/.copilot" ]] && found="${found} copilot"
  [[ -d "${HOME_DIR}/.codeium/windsurf" ]] && found="${found} windsurf"
  found="$(trim "$found")"
  if [[ -z "$found" ]]; then
    printf 'universal'
  else
    printf '%s' "$found"
  fi
}

parse_tool_selection() {
  local raw
  raw="$(trim "$(to_lower "$1")")"
  local default_list="$2"
  if [[ -z "$raw" ]]; then
    printf '%s' "$default_list"
    return 0
  fi
  if [[ "$raw" == "all" ]]; then
    printf '%s' "$ALL_TOOLS"
    return 0
  fi

  local valid_arr=($ALL_TOOLS)
  local selected=""
  local old_ifs="$IFS"
  IFS=','
  local tok
  for tok in $raw; do
    tok="$(trim "$tok")"
    [[ -z "$tok" ]] && continue
    if [[ "$tok" =~ ^[0-9]+$ ]]; then
      local idx=$((tok - 1))
      if [[ "$idx" -ge 0 && "$idx" -lt "${#valid_arr[@]}" ]]; then
        tok="${valid_arr[$idx]}"
      else
        IFS="$old_ifs"
        die "Invalid tool index: ${tok}"
      fi
    fi
    if ! contains_word "$tok" "${valid_arr[@]}"; then
      IFS="$old_ifs"
      die "Unknown tool '${tok}'. Supported: ${ALL_TOOLS// /, }, all"
    fi
    case " ${selected} " in
      *" ${tok} "*) ;;
      *) selected="${selected} ${tok}" ;;
    esac
  done
  IFS="$old_ifs"
  selected="$(trim "$selected")"
  if [[ -z "$selected" ]]; then
    printf '%s' "$default_list"
  else
    printf '%s' "$selected"
  fi
}

select_tools() {
  local detected
  detected="$(detect_tools)"
  if [[ -n "$TOOLS" ]]; then
    parse_tool_selection "$TOOLS" "$detected"
    return 0
  fi
  if [[ "$ASSUME_YES" == "1" ]]; then
    printf '%s' "$detected"
    return 0
  fi
  if [[ ! -r /dev/tty ]]; then
    printf '%s' "$detected"
    return 0
  fi

  local valid_arr=($ALL_TOOLS)
  printf '\nSelect target AI tools (comma-separated numbers/names, or "all"):\n' > /dev/tty
  local i=0
  for t in "${valid_arr[@]}"; do
    i=$((i + 1))
    local mark=""
    if contains_word "$t" $detected; then
      mark=" [detected]"
    fi
    printf '  %d) %s%s\n' "$i" "$t" "$mark" > /dev/tty
  done
  local default_csv="${detected// /,}"
  local answer=""
  printf 'Press Enter for default [%s]: ' "$default_csv" > /dev/tty
  IFS= read -r answer < /dev/tty || answer=""
  parse_tool_selection "$answer" "$detected"
}

read_manifest() {
  local target_dir="$1"
  local mf="${target_dir}/${MANIFEST_FILE}"
  if [[ -f "$mf" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
      line="$(trim "${line%$'\r'}")"
      [[ -n "$line" && "$line" == *:* ]] && printf '%s\n' "$line"
    done < "$mf"
  fi
}

write_manifest() {
  local target_dir="$1"
  shift
  local mf="${target_dir}/${MANIFEST_FILE}"
  if [[ $# -eq 0 ]]; then
    rm -f "$mf"
    return 0
  fi
  mkdir -p "$target_dir"
  printf '%s\n' "$@" | sort -u > "$mf"
}

copy_dir_exact() {
  local src="$1"
  local dst="$2"
  rm -rf "$dst"
  mkdir -p "$dst"
  cp -R "${src}/." "$dst/"
}

copy_dir_filtered() {
  local src="$1"
  local dst="$2"
  rm -rf "$dst"
  mkdir -p "$dst"
  tar -C "$src" \
    --exclude='./.git' \
    --exclude='./.github' \
    --exclude='./tests' \
    --exclude='./node_modules' \
    -cf - . | tar -C "$dst" -xf -
}

resolve_impeccable_dir() {
  local repo_root="$1"
  local tool_id="$2"
  local preferred=".agents/skills/impeccable"
  case "$tool_id" in
    antigravity) preferred=".agent/skills/impeccable" ;;
    claude)      preferred=".claude/skills/impeccable" ;;
    cursor)      preferred=".cursor/skills/impeccable" ;;
    gemini)      preferred=".gemini/skills/impeccable" ;;
    copilot)     preferred=".github/skills/impeccable" ;;
  esac
  local cand
  for cand in "$preferred" ".agents/skills/impeccable" ".claude/skills/impeccable"; do
    if [[ -f "${repo_root}/${cand}/SKILL.md" ]]; then
      printf '%s\n' "${repo_root}/${cand}"
      return 0
    fi
  done
  return 1
}

find_immediate_skills() {
  local base_dir="$1"
  [[ -d "$base_dir" ]] || return 0
  local d
  for d in "$base_dir"/*; do
    if [[ -d "$d" && -f "${d}/SKILL.md" ]]; then
      printf '%s\n' "$d"
    fi
  done
}

find_recursive_skills() {
  local base_dir="$1"
  [[ -d "$base_dir" ]] || return 0
  find "$base_dir" -type f -name 'SKILL.md' | sort | while IFS= read -r f; do
    local rel="${f#${base_dir}/}"
    case "$rel" in
      .*|*/.*) continue ;;
    esac
    dirname "$f"
  done
}

stage_pack() {
  local p_id="$1"
  local p_mode="$2"
  local p_src="$3"
  local p_plugin="$4"
  local p_filter="$5"
  local repo_root="$6"
  local asset_root="$7"
  local fmt="$8"
  local tool_id="$9"
  local stage_dir="${10}"
  local out_names_file="${11}"
  local out_count_file="${12}"

  rm -rf "$stage_dir"
  mkdir -p "$stage_dir"
  : > "$out_names_file"
  local skill_count=0

  if [[ "$fmt" == "antigravity_plugins" ]]; then
    if [[ "$p_mode" == "anthropic_split" ]]; then
      local doc_dir="${stage_dir}/document-skills"
      local ex_dir="${stage_dir}/example-skills"
      local doc_count=0
      local ex_count=0
      local s
      while IFS= read -r s; do
        [[ -z "$s" ]] && continue
        local sname
        sname="$(basename "$s")"
        if contains_csv "$sname" "$p_filter"; then
          mkdir -p "${doc_dir}/skills"
          copy_dir_exact "$s" "${doc_dir}/skills/${sname}"
          doc_count=$((doc_count + 1))
        else
          mkdir -p "${ex_dir}/skills"
          copy_dir_exact "$s" "${ex_dir}/skills/${sname}"
          ex_count=$((ex_count + 1))
        fi
        skill_count=$((skill_count + 1))
      done < <(find_immediate_skills "${repo_root}/${p_src}")
      [[ "$skill_count" -gt 0 ]] || die "No skills found for ${p_id} in ${repo_root}/${p_src}"
      if [[ "$doc_count" -gt 0 ]]; then
        [[ -f "${asset_root}/templates/antigravity/document-skills/plugin.json" ]] && cp "${asset_root}/templates/antigravity/document-skills/plugin.json" "${doc_dir}/plugin.json"
        printf 'document-skills\n' >> "$out_names_file"
      fi
      if [[ "$ex_count" -gt 0 ]]; then
        [[ -f "${asset_root}/templates/antigravity/example-skills/plugin.json" ]] && cp "${asset_root}/templates/antigravity/example-skills/plugin.json" "${ex_dir}/plugin.json"
        printf 'example-skills\n' >> "$out_names_file"
      fi
    elif [[ "$p_mode" == "superpowers_plugin" ]]; then
      local pdir="${stage_dir}/${p_plugin}"
      copy_dir_filtered "$repo_root" "$pdir"
      [[ -f "${asset_root}/templates/antigravity/${p_plugin}/plugin.json" ]] && cp "${asset_root}/templates/antigravity/${p_plugin}/plugin.json" "${pdir}/plugin.json"
      [[ -f "${asset_root}/templates/antigravity/${p_plugin}/hooks.json" ]] && cp "${asset_root}/templates/antigravity/${p_plugin}/hooks.json" "${pdir}/hooks.json"
      if [[ -f "${asset_root}/templates/antigravity/${p_plugin}/hooks/session-start-jetski.sh" ]]; then
        mkdir -p "${pdir}/hooks"
        cp "${asset_root}/templates/antigravity/${p_plugin}/hooks/session-start-jetski.sh" "${pdir}/hooks/session-start-jetski.sh"
        chmod +x "${pdir}/hooks/session-start-jetski.sh"
      fi
      while IFS= read -r s; do
        [[ -z "$s" ]] && continue
        skill_count=$((skill_count + 1))
      done < <(find_immediate_skills "${pdir}/skills")
      [[ "$skill_count" -gt 0 ]] || die "No skills found in superpowers plugin at ${pdir}/skills"
      printf '%s\n' "$p_plugin" >> "$out_names_file"
    else
      local pdir="${stage_dir}/${p_plugin}"
      mkdir -p "${pdir}/skills"
      [[ -f "${asset_root}/templates/antigravity/${p_plugin}/plugin.json" ]] && cp "${asset_root}/templates/antigravity/${p_plugin}/plugin.json" "${pdir}/plugin.json"
      local skill_list_file="${stage_dir}.list"
      : > "$skill_list_file"
      if [[ "$p_mode" == "skills_dirs" ]]; then
        local old_ifs="$IFS"
        IFS='|'
        local cand
        for cand in $p_src; do
          cand="$(trim "$cand")"
          if [[ -d "${repo_root}/${cand}" ]]; then
            find_immediate_skills "${repo_root}/${cand}" > "$skill_list_file"
            if [[ -s "$skill_list_file" ]]; then
              break
            fi
          fi
        done
        IFS="$old_ifs"
      elif [[ "$p_mode" == "recursive_skills" ]]; then
        find_recursive_skills "${repo_root}/${p_src}" > "$skill_list_file"
      elif [[ "$p_mode" == "impeccable_tool" ]]; then
        resolve_impeccable_dir "$repo_root" "antigravity" > "$skill_list_file" || true
      fi
      local seen_file="${stage_dir}.seen"
      : > "$seen_file"
      local s
      while IFS= read -r s; do
        [[ -z "$s" ]] && continue
        local sname
        sname="$(basename "$s")"
        if grep -Fxq "$sname" "$seen_file"; then
          warn "Duplicate skill name '${sname}' found at ${s}; keeping first."
          continue
        fi
        printf '%s\n' "$sname" >> "$seen_file"
        copy_dir_exact "$s" "${pdir}/skills/${sname}"
        skill_count=$((skill_count + 1))
      done < "$skill_list_file"
      rm -f "$skill_list_file" "$seen_file"
      [[ "$skill_count" -gt 0 ]] || die "No skills found for ${p_id} in ${repo_root}"
      printf '%s\n' "$p_plugin" >> "$out_names_file"
    fi
  else
    local skill_list_file="${stage_dir}.list"
    : > "$skill_list_file"
    if [[ "$p_mode" == "skills_dirs" ]]; then
      local old_ifs="$IFS"
      IFS='|'
      local cand
      for cand in $p_src; do
        cand="$(trim "$cand")"
        if [[ -d "${repo_root}/${cand}" ]]; then
          find_immediate_skills "${repo_root}/${cand}" > "$skill_list_file"
          if [[ -s "$skill_list_file" ]]; then
            break
          fi
        fi
      done
      IFS="$old_ifs"
    elif [[ "$p_mode" == "anthropic_split" || "$p_mode" == "superpowers_plugin" ]]; then
      find_immediate_skills "${repo_root}/${p_src}" > "$skill_list_file"
    elif [[ "$p_mode" == "recursive_skills" ]]; then
      find_recursive_skills "${repo_root}/${p_src}" > "$skill_list_file"
    elif [[ "$p_mode" == "impeccable_tool" ]]; then
      resolve_impeccable_dir "$repo_root" "$tool_id" > "$skill_list_file" || true
    fi
    local seen_file="${stage_dir}.seen"
    : > "$seen_file"
    local s
    while IFS= read -r s; do
      [[ -z "$s" ]] && continue
      local sname
      sname="$(basename "$s")"
      if grep -Fxq "$sname" "$seen_file"; then
        warn "Duplicate skill name '${sname}' found at ${s}; keeping first."
        continue
      fi
      printf '%s\n' "$sname" >> "$seen_file"
      copy_dir_exact "$s" "${stage_dir}/${sname}"
      printf '%s\n' "$sname" >> "$out_names_file"
      skill_count=$((skill_count + 1))
    done < "$skill_list_file"
    rm -f "$skill_list_file" "$seen_file"
    [[ "$skill_count" -gt 0 ]] || die "No skills found for ${p_id} in ${repo_root}"
  fi

  printf '%d' "$skill_count" > "$out_count_file"
}

ASSET_ROOT="$(resolve_asset_root)"
SOURCES_FILE="${ASSET_ROOT}/sources.tsv"
[[ -f "$SOURCES_FILE" ]] || die "sources.tsv not found at ${SOURCES_FILE}"

# Load sources.tsv into parallel indexed arrays (bash 3.2 compatible)
P_IDS=()
P_NAMES=()
P_REPOS=()
P_BRANCHES=()
P_MODES=()
P_SRCS=()
P_PLUGINS=()
P_FILTERS=()

is_header=1
while IFS=$'\t' read -r c_id c_name c_repo c_branch c_mode c_src c_plugin c_filter || [[ -n "${c_id:-}" ]]; do
  c_id="${c_id%$'\r'}"
  c_filter="${c_filter%$'\r'}"
  [[ -z "$c_id" ]] && continue
  case "$c_id" in \#*) continue ;; esac
  if [[ "$is_header" -eq 1 ]]; then
    is_header=0
    continue
  fi
  P_IDS+=("$c_id")
  P_NAMES+=("$c_name")
  P_REPOS+=("$c_repo")
  P_BRANCHES+=("$c_branch")
  P_MODES+=("$c_mode")
  P_SRCS+=("$c_src")
  P_PLUGINS+=("$c_plugin")
  P_FILTERS+=("$c_filter")
done < "$SOURCES_FILE"

if [[ "$LIST_ONLY" == "1" ]]; then
  printf '\nAvailable skill packs:\n'
  printf '%-22s %-36s %-40s %s\n' 'ID' 'DISPLAY NAME' 'UPSTREAM REPO' 'MODE'
  printf '%-22s %-36s %-40s %s\n' '----------------------' '------------------------------------' '----------------------------------------' '------------------'
  i=0
  while [[ "$i" -lt "${#P_IDS[@]}" ]]; do
    printf '%-22s %-36s %-40s %s\n' "${P_IDS[$i]}" "${P_NAMES[$i]}" "${P_REPOS[$i]}" "${P_MODES[$i]}"
    i=$((i + 1))
  done
  exit 0
fi

# Resolve selected pack indices
SELECTED_INDICES=()
if [[ -n "$ONLY" ]]; then
  old_ifs="$IFS"
  IFS=','
  for wid in $ONLY; do
    wid="$(trim "$(to_lower "$wid")")"
    [[ -z "$wid" ]] && continue
    matched=-1
    i=0
    while [[ "$i" -lt "${#P_IDS[@]}" ]]; do
      if [[ "${P_IDS[$i]}" == "$wid" ]]; then
        matched=$i
        break
      fi
      i=$((i + 1))
    done
    if [[ "$matched" -lt 0 ]]; then
      IFS="$old_ifs"
      die "Unknown pack '${wid}'. Valid packs: ${P_IDS[*]}"
    fi
    SELECTED_INDICES+=("$matched")
  done
  IFS="$old_ifs"
else
  i=0
  while [[ "$i" -lt "${#P_IDS[@]}" ]]; do
    SELECTED_INDICES+=("$i")
    i=$((i + 1))
  done
fi

SELECTED_PACK_IDS=()
for idx in "${SELECTED_INDICES[@]}"; do
  SELECTED_PACK_IDS+=("${P_IDS[$idx]}")
done

SELECTED_TOOLS_STR="$(select_tools)"
SELECTED_TOOLS=($SELECTED_TOOLS_STR)

# Deduplicate destinations by format|path
TARGET_FORMATS=()
TARGET_PATHS=()
TARGET_PRIMARY=()
TARGET_LABELS=()

for tid in "${SELECTED_TOOLS[@]}"; do
  fmt="$(tool_format "$tid")"
  tpath="$(tool_path "$tid")"
  found_idx=-1
  j=0
  while [[ "$j" -lt "${#TARGET_PATHS[@]}" ]]; do
    if [[ "${TARGET_FORMATS[$j]}" == "$fmt" && "${TARGET_PATHS[$j]}" == "$tpath" ]]; then
      found_idx=$j
      break
    fi
    j=$((j + 1))
  done
  if [[ "$found_idx" -ge 0 ]]; then
    TARGET_LABELS[$found_idx]="${TARGET_LABELS[$found_idx]}, ${tid}"
  else
    TARGET_FORMATS+=("$fmt")
    TARGET_PATHS+=("$tpath")
    TARGET_PRIMARY+=("$tid")
    TARGET_LABELS+=("$tid")
  fi
done

printf '\nSix AI Skills Installer (scope: %s)\n' "$SCOPE"
printf 'Target tools: %s\n' "$(echo "${SELECTED_TOOLS[*]}" | sed 's/ /, /g')"
printf 'Skill packs:  %s\n' "$(echo "${SELECTED_PACK_IDS[*]}" | sed 's/ /, /g')"
if [[ "$DRY_RUN" == "1" ]]; then
  printf 'Mode:         DRY RUN (no files will be modified)\n'
fi

if [[ "$UNINSTALL" == "1" ]]; then
  j=0
  while [[ "$j" -lt "${#TARGET_PATHS[@]}" ]]; do
    tpath="${TARGET_PATHS[$j]}"
    label="${TARGET_LABELS[$j]}"
    KEEP_ENTRIES=()
    removed=0
    if [[ -f "${tpath}/${MANIFEST_FILE}" ]]; then
      while IFS= read -r entry; do
        [[ -z "$entry" ]] && continue
        epack="${entry%%:*}"
        edir="${entry#*:}"
        if contains_word "$epack" "${SELECTED_PACK_IDS[@]}"; then
          if [[ "$DRY_RUN" == "1" ]]; then
            info "[DRY-RUN] Would remove ${tpath}/${edir} (${entry})"
          else
            rm -rf "${tpath}/${edir}"
          fi
          removed=$((removed + 1))
        else
          KEEP_ENTRIES+=("$entry")
        fi
      done < <(read_manifest "$tpath")
      if [[ "$DRY_RUN" == "1" ]]; then
        info "[DRY-RUN] Would remove ${removed} managed item(s) from ${tpath} (${label})"
      else
        if [[ "${#KEEP_ENTRIES[@]}" -gt 0 ]]; then
          write_manifest "$tpath" "${KEEP_ENTRIES[@]}"
        else
          write_manifest "$tpath"
        fi
        ok "Removed ${removed} managed item(s) from ${tpath} (${label})"
      fi
    else
      info "Nothing tracked to uninstall in ${tpath} (${label})"
    fi
    j=$((j + 1))
  done
  exit 0
fi

if [[ "$DRY_RUN" == "1" ]]; then
  j=0
  while [[ "$j" -lt "${#TARGET_PATHS[@]}" ]]; do
    info "[DRY-RUN] Would install ${#SELECTED_INDICES[@]} pack(s) into ${TARGET_PATHS[$j]} (${TARGET_LABELS[$j]}, format: ${TARGET_FORMATS[$j]})"
    j=$((j + 1))
  done
  exit 0
fi

CACHE_DIR="${TMP_ROOT}/cache"
STAGE_ROOT="${TMP_ROOT}/stage"
mkdir -p "$CACHE_DIR" "$STAGE_ROOT"

# Download each selected upstream archive once
PACK_REPO_ROOTS=()
for idx in "${SELECTED_INDICES[@]}"; do
  rroot="$(fetch_repo_root "${P_REPOS[$idx]}" "${P_BRANCHES[$idx]}" "$CACHE_DIR" "$ARCHIVE_BASE")"
  PACK_REPO_ROOTS[$idx]="$rroot"
done

printf '\n'
j=0
while [[ "$j" -lt "${#TARGET_PATHS[@]}" ]]; do
  tpath="${TARGET_PATHS[$j]}"
  fmt="${TARGET_FORMATS[$j]}"
  primary="${TARGET_PRIMARY[$j]}"
  label="${TARGET_LABELS[$j]}"
  mkdir -p "$tpath"

  FINAL_ENTRIES=()
  OLD_SELECTED_ENTRIES=()
  while IFS= read -r entry; do
    [[ -z "$entry" ]] && continue
    epack="${entry%%:*}"
    if contains_word "$epack" "${SELECTED_PACK_IDS[@]}"; then
      OLD_SELECTED_ENTRIES+=("$entry")
    else
      FINAL_ENTRIES+=("$entry")
    fi
  done < <(read_manifest "$tpath")

  total_items=0
  total_skills=0

  for idx in "${SELECTED_INDICES[@]}"; do
    pid="${P_IDS[$idx]}"
    sdir="${STAGE_ROOT}/${pid}_${j}"
    names_file="${sdir}.names"
    count_file="${sdir}.count"
    stage_pack \
      "$pid" \
      "${P_MODES[$idx]}" \
      "${P_SRCS[$idx]}" \
      "${P_PLUGINS[$idx]}" \
      "${P_FILTERS[$idx]}" \
      "${PACK_REPO_ROOTS[$idx]}" \
      "$ASSET_ROOT" \
      "$fmt" \
      "$primary" \
      "$sdir" \
      "$names_file" \
      "$count_file"

    # Remove previously tracked items for this pack only after staging succeeds
    if [[ "${#OLD_SELECTED_ENTRIES[@]}" -gt 0 ]]; then
      for oe in "${OLD_SELECTED_ENTRIES[@]}"; do
        opack="${oe%%:*}"
        odir="${oe#*:}"
        if [[ "$opack" == "$pid" ]]; then
          rm -rf "${tpath}/${odir}"
        fi
      done
    fi

    while IFS= read -r dname; do
      [[ -z "$dname" ]] && continue
      copy_dir_exact "${sdir}/${dname}" "${tpath}/${dname}"
      FINAL_ENTRIES+=("${pid}:${dname}")
      total_items=$((total_items + 1))
    done < "$names_file"

    sc="$(cat "$count_file")"
    total_skills=$((total_skills + sc))
    rm -rf "$sdir" "$names_file" "$count_file"
  done

  if [[ "${#FINAL_ENTRIES[@]}" -gt 0 ]]; then
    write_manifest "$tpath" "${FINAL_ENTRIES[@]}"
  fi
  ok "Installed ${total_items} item(s) (${total_skills} skills) into ${tpath} (${label})"
  j=$((j + 1))
done

printf '\nInstallation complete!\n'
if contains_word "antigravity" "${SELECTED_TOOLS[@]}" && [[ "$SCOPE" != "project" ]]; then
  printf '  - Antigravity: reload or check Plugins page to toggle each of the 7 plugins.\n'
fi
if contains_word "ui-ux-pro-max" "${SELECTED_PACK_IDS[@]}"; then
  printf '  - Optional: ui-ux-pro-max search scripts use Python 3 (python3 --version).\n'
fi
if contains_word "impeccable" "${SELECTED_PACK_IDS[@]}" && { contains_word "claude" "${SELECTED_TOOLS[@]}" || contains_word "cursor" "${SELECTED_TOOLS[@]}"; }; then
  printf '  - Optional: For Impeccable native edit hooks on Claude/Cursor, run: npx impeccable install\n'
fi
