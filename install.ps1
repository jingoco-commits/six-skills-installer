<#
.SYNOPSIS
    Multi-tool one-click installer for the Six AI Skills bundle.

.DESCRIPTION
    Fetches the latest versions of six upstream AI skill repositories and
    installs them in the layout expected by Google Antigravity, Claude Code,
    Cursor, OpenAI Codex CLI, Gemini CLI, GitHub Copilot, Windsurf, or the
    universal .agents/skills directory.

    Designed for Windows PowerShell 5.1+ with zero external dependencies.
    Source: https://github.com/jingoco-commits/six-skills-installer

.EXAMPLE
    irm https://raw.githubusercontent.com/jingoco-commits/six-skills-installer/main/install.ps1 | iex

.EXAMPLE
    $env:SIX_SKILLS_TOOLS = "antigravity,claude"
    irm https://raw.githubusercontent.com/jingoco-commits/six-skills-installer/main/install.ps1 | iex

.EXAMPLE
    .\install.ps1 -Tools antigravity,cursor -Only mattpocock-skills,superpowers
#>
param(
    [string[]]$Tools = $(if ($env:SIX_SKILLS_TOOLS) { @($env:SIX_SKILLS_TOOLS) } else { @() }),
    [string[]]$Only = $(if ($env:SIX_SKILLS_ONLY) { @($env:SIX_SKILLS_ONLY) } else { @() }),
    [switch]$Project,
    [switch]$DryRun,
    [switch]$List,
    [switch]$Uninstall,
    [switch]$Yes,
    [string]$Repo = $(if ($env:SIX_SKILLS_REPO) { $env:SIX_SKILLS_REPO } else { 'jingoco-commits/six-skills-installer' }),
    [string]$Ref = $(if ($env:SIX_SKILLS_REF) { $env:SIX_SKILLS_REF } else { 'main' }),
    [string]$HomeDir = $(if ($env:SIX_SKILLS_HOME) { $env:SIX_SKILLS_HOME } else { $env:USERPROFILE }),
    [string]$WorkDir = $(if ($env:SIX_SKILLS_WORKDIR) { $env:SIX_SKILLS_WORKDIR } else { (Get-Location).Path }),
    [string]$ArchiveBaseUrl = $env:SIX_SKILLS_ARCHIVE_BASE
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

# Support environment-variable equivalents when invoked via `irm ... | iex`
if (-not $Project -and $env:SIX_SKILLS_SCOPE -eq 'project') { $Project = $true }
if (-not $DryRun -and $env:SIX_SKILLS_DRY_RUN -eq '1') { $DryRun = $true }
if (-not $List -and $env:SIX_SKILLS_LIST -eq '1') { $List = $true }
if (-not $Uninstall -and $env:SIX_SKILLS_UNINSTALL -eq '1') { $Uninstall = $true }
if (-not $Yes -and $env:SIX_SKILLS_YES -eq '1') { $Yes = $true }

# Ensure TLS 1.2 on Windows PowerShell 5.1
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
}

$script:ManifestFileName = '.six-skills-installed'
$script:ValidTools = @('antigravity', 'claude', 'cursor', 'codex', 'gemini', 'copilot', 'windsurf', 'universal')
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Join-PathMulti {
    param([string[]]$Parts)
    $result = $Parts[0]
    for ($i = 1; $i -lt $Parts.Count; $i++) {
        $result = Join-Path $result $Parts[$i]
    }
    return $result
}

function Write-Info {
    param([string]$Message)
    Write-Host "[INFO] $Message"
}

function Write-Warn {
    param([string]$Message)
    Write-Host "[WARN] $Message" -ForegroundColor Yellow
}

function Write-Ok {
    param([string]$Message)
    Write-Host "[OK]   $Message" -ForegroundColor Green
}

function Ensure-Directory {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        New-Item -ItemType Directory -Path $Path -Force | Out-Null
    }
}

function Remove-DirectorySafe {
    param([string]$Path)
    if (Test-Path -LiteralPath $Path) {
        Remove-Item -LiteralPath $Path -Recurse -Force
    }
}

function Copy-DirectoryContents {
    param(
        [string]$Source,
        [string]$Destination,
        [string[]]$ExcludeNames = @()
    )
    Ensure-Directory -Path $Destination
    $items = Get-ChildItem -LiteralPath $Source -Force
    foreach ($item in $items) {
        if ($ExcludeNames -contains $item.Name) {
            continue
        }
        $target = Join-Path $Destination $item.Name
        if ($item.PSIsContainer) {
            Copy-DirectoryContents -Source $item.FullName -Destination $target -ExcludeNames $ExcludeNames
        } else {
            Copy-Item -LiteralPath $item.FullName -Destination $target -Force
        }
    }
}

function Copy-DirectoryExact {
    param(
        [string]$Source,
        [string]$Destination
    )
    if (Test-Path -LiteralPath $Destination) {
        Remove-Item -LiteralPath $Destination -Recurse -Force
    }
    Ensure-Directory -Path $Destination
    Copy-DirectoryContents -Source $Source -Destination $Destination
}

function Get-ZipExtractedRoot {
    param(
        [string]$ZipPath,
        [string]$ExtractDir
    )
    Remove-DirectorySafe -Path $ExtractDir
    Ensure-Directory -Path $ExtractDir
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($ZipPath, $ExtractDir)
    $children = @(Get-ChildItem -LiteralPath $ExtractDir -Directory -Force)
    if ($children.Count -eq 1) {
        return $children[0].FullName
    }
    return $ExtractDir
}

function Get-RepoArchiveRoot {
    param(
        [string]$RepoSlug,
        [string]$Branch,
        [string]$CacheDir,
        [string]$ArchiveBase
    )
    $safeKey = $RepoSlug.Replace('/', '__')
    $cachedRootFile = Join-Path $CacheDir ($safeKey + '.root.txt')
    if (Test-Path -LiteralPath $cachedRootFile -PathType Leaf) {
        $existing = [System.IO.File]::ReadAllText($cachedRootFile).Trim()
        if ($existing -and (Test-Path -LiteralPath $existing -PathType Container)) {
            return $existing
        }
    }

    Ensure-Directory -Path $CacheDir
    $zipPath = Join-Path $CacheDir ($safeKey + '.zip')
    $extractDir = Join-Path $CacheDir ($safeKey + '_src')

    if ($ArchiveBase) {
        if (Test-Path -LiteralPath $ArchiveBase -PathType Container) {
            $candidate1 = Join-Path $ArchiveBase ($safeKey + '.zip')
            $candidate2 = Join-Path $ArchiveBase ($safeKey + '-' + $Branch + '.zip')
            if (Test-Path -LiteralPath $candidate1 -PathType Leaf) {
                Copy-Item -LiteralPath $candidate1 -Destination $zipPath -Force
            } elseif (Test-Path -LiteralPath $candidate2 -PathType Leaf) {
                Copy-Item -LiteralPath $candidate2 -Destination $zipPath -Force
            } else {
                throw "Local archive not found for $RepoSlug in $ArchiveBase (expected $safeKey.zip)"
            }
        } else {
            $trimmedBase = $ArchiveBase.TrimEnd('/')
            $url = "$trimmedBase/$safeKey.zip"
            Write-Info "Downloading $RepoSlug from $url ..."
            Invoke-WebRequest -Uri $url -OutFile $zipPath -UseBasicParsing
        }
    } else {
        $url = "https://github.com/$RepoSlug/archive/refs/heads/$Branch.zip"
        Write-Info "Downloading $RepoSlug ($Branch) ..."
        Invoke-WebRequest -Uri $url -OutFile $zipPath -UseBasicParsing
    }

    $rootPath = Get-ZipExtractedRoot -ZipPath $zipPath -ExtractDir $extractDir
    [System.IO.File]::WriteAllText($cachedRootFile, $rootPath, $script:Utf8NoBom)
    return $rootPath
}

function Resolve-InstallerAssetRoot {
    param(
        [string]$TempRoot,
        [string]$RepoSlug,
        [string]$Branch
    )
    $localRoot = ''
    if ($PSScriptRoot) {
        $localRoot = $PSScriptRoot
    } elseif ($MyInvocation.MyCommand.Path) {
        $localRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
    }

    if ($localRoot) {
        $localTsv = Join-Path $localRoot 'sources.tsv'
        $localTemplates = Join-Path $localRoot 'templates'
        if ((Test-Path -LiteralPath $localTsv -PathType Leaf) -and (Test-Path -LiteralPath $localTemplates -PathType Container)) {
            return $localRoot
        }
    }

    Write-Info "Bootstrapping manifest and templates from $RepoSlug ($Branch) ..."
    $selfCache = Join-Path $TempRoot 'self'
    return Get-RepoArchiveRoot -RepoSlug $RepoSlug -Branch $Branch -CacheDir $selfCache -ArchiveBase ''
}

function Read-SourcesManifest {
    param([string]$ManifestPath)
    if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) {
        throw "sources.tsv not found at $ManifestPath"
    }
    $lines = [System.IO.File]::ReadAllLines($ManifestPath)
    $rows = @()
    $isHeader = $true
    foreach ($rawLine in $lines) {
        $line = $rawLine.TrimEnd("`r")
        if (-not $line -or $line.StartsWith('#')) {
            continue
        }
        if ($isHeader) {
            $isHeader = $false
            continue
        }
        $cols = $line.Split("`t")
        if ($cols.Count -lt 8) {
            throw "Invalid row in sources.tsv (expected 8 tab-separated columns): $line"
        }
        $rows += [pscustomobject]@{
            Id                = $cols[0].Trim()
            DisplayName       = $cols[1].Trim()
            Repo              = $cols[2].Trim()
            Branch            = $cols[3].Trim()
            Mode              = $cols[4].Trim()
            SourcePath        = $cols[5].Trim()
            AntigravityPlugin = $cols[6].Trim()
            FilterList        = $cols[7].Trim()
        }
    }
    return $rows
}

function Get-ToolConfig {
    param(
        [string]$ToolId,
        [bool]$IsProjectScope,
        [string]$BaseHome,
        [string]$BaseWork
    )
    if ($IsProjectScope) {
        switch ($ToolId) {
            'antigravity' { return [pscustomobject]@{ Id = $ToolId; Format = 'flat_skills'; Path = (Join-PathMulti @($BaseWork, '.agents', 'skills')) } }
            'claude'      { return [pscustomobject]@{ Id = $ToolId; Format = 'flat_skills'; Path = (Join-PathMulti @($BaseWork, '.claude', 'skills')) } }
            'cursor'      { return [pscustomobject]@{ Id = $ToolId; Format = 'flat_skills'; Path = (Join-PathMulti @($BaseWork, '.cursor', 'skills')) } }
            'codex'       { return [pscustomobject]@{ Id = $ToolId; Format = 'flat_skills'; Path = (Join-PathMulti @($BaseWork, '.agents', 'skills')) } }
            'gemini'      { return [pscustomobject]@{ Id = $ToolId; Format = 'flat_skills'; Path = (Join-PathMulti @($BaseWork, '.gemini', 'skills')) } }
            'copilot'     { return [pscustomobject]@{ Id = $ToolId; Format = 'flat_skills'; Path = (Join-PathMulti @($BaseWork, '.github', 'skills')) } }
            'windsurf'    { return [pscustomobject]@{ Id = $ToolId; Format = 'flat_skills'; Path = (Join-PathMulti @($BaseWork, '.windsurf', 'skills')) } }
            'universal'   { return [pscustomobject]@{ Id = $ToolId; Format = 'flat_skills'; Path = (Join-PathMulti @($BaseWork, '.agents', 'skills')) } }
            default       { throw "Unknown tool: $ToolId" }
        }
    } else {
        switch ($ToolId) {
            'antigravity' { return [pscustomobject]@{ Id = $ToolId; Format = 'antigravity_plugins'; Path = (Join-PathMulti @($BaseHome, '.gemini', 'config', 'plugins')) } }
            'claude'      { return [pscustomobject]@{ Id = $ToolId; Format = 'flat_skills'; Path = (Join-PathMulti @($BaseHome, '.claude', 'skills')) } }
            'cursor'      { return [pscustomobject]@{ Id = $ToolId; Format = 'flat_skills'; Path = (Join-PathMulti @($BaseHome, '.cursor', 'skills')) } }
            'codex'       { return [pscustomobject]@{ Id = $ToolId; Format = 'flat_skills'; Path = (Join-PathMulti @($BaseHome, '.agents', 'skills')) } }
            'gemini'      { return [pscustomobject]@{ Id = $ToolId; Format = 'flat_skills'; Path = (Join-PathMulti @($BaseHome, '.gemini', 'skills')) } }
            'copilot'     { return [pscustomobject]@{ Id = $ToolId; Format = 'flat_skills'; Path = (Join-PathMulti @($BaseHome, '.copilot', 'skills')) } }
            'windsurf'    { return [pscustomobject]@{ Id = $ToolId; Format = 'flat_skills'; Path = (Join-PathMulti @($BaseHome, '.codeium', 'windsurf', 'skills')) } }
            'universal'   { return [pscustomobject]@{ Id = $ToolId; Format = 'flat_skills'; Path = (Join-PathMulti @($BaseHome, '.agents', 'skills')) } }
            default       { throw "Unknown tool: $ToolId" }
        }
    }
}

function Detect-InstalledTools {
    param([string]$BaseHome)
    $detected = @()
    if (Test-Path -LiteralPath (Join-PathMulti @($BaseHome, '.gemini', 'config')) -PathType Container) { $detected += 'antigravity' }
    if (Test-Path -LiteralPath (Join-Path $BaseHome '.claude') -PathType Container) { $detected += 'claude' }
    if (Test-Path -LiteralPath (Join-Path $BaseHome '.cursor') -PathType Container) { $detected += 'cursor' }
    if ((Test-Path -LiteralPath (Join-Path $BaseHome '.codex') -PathType Container) -or (Test-Path -LiteralPath (Join-Path $BaseHome '.agents') -PathType Container)) { $detected += 'codex' }
    if (Test-Path -LiteralPath (Join-Path $BaseHome '.gemini') -PathType Container) { $detected += 'gemini' }
    if (Test-Path -LiteralPath (Join-Path $BaseHome '.copilot') -PathType Container) { $detected += 'copilot' }
    if (Test-Path -LiteralPath (Join-PathMulti @($BaseHome, '.codeium', 'windsurf')) -PathType Container) { $detected += 'windsurf' }
    if ($detected.Count -eq 0) {
        return @('universal')
    }
    return $detected
}

function Parse-ToolSelection {
    param(
        [string]$RawInput,
        [string[]]$DefaultTools
    )
    $cleaned = $RawInput.Trim().ToLowerInvariant()
    if (-not $cleaned) {
        return $DefaultTools
    }
    if ($cleaned -eq 'all') {
        return $script:ValidTools
    }
    $selected = @()
    $tokens = $cleaned -split '[,\s]+'
    foreach ($tok in $tokens) {
        $t = $tok.Trim()
        if (-not $t) { continue }
        $num = 0
        if ([int]::TryParse($t, [ref]$num)) {
            if ($num -ge 1 -and $num -le $script:ValidTools.Count) {
                $t = $script:ValidTools[$num - 1]
            } else {
                throw "Invalid tool index: $num"
            }
        }
        if ($script:ValidTools -notcontains $t) {
            throw "Unknown tool '$t'. Supported: $($script:ValidTools -join ', '), all"
        }
        if ($selected -notcontains $t) {
            $selected += $t
        }
    }
    if ($selected.Count -eq 0) {
        return $DefaultTools
    }
    return $selected
}

function Select-Tools {
    param(
        [string[]]$ToolsArg,
        [bool]$AssumeYes,
        [string]$BaseHome
    )
    $detected = Detect-InstalledTools -BaseHome $BaseHome
    $joinedTools = ($ToolsArg | Where-Object { $_ }) -join ','
    if ($joinedTools) {
        return Parse-ToolSelection -RawInput $joinedTools -DefaultTools $detected
    }
    if ($AssumeYes) {
        return $detected
    }

    # Try interactive prompt only when host supports user input
    $canPrompt = $true
    try {
        if ([Environment]::UserInteractive -eq $false) {
            $canPrompt = $false
        }
    } catch {
        $canPrompt = $false
    }

    if (-not $canPrompt) {
        return $detected
    }

    Write-Host ''
    Write-Host 'Select target AI tools (comma-separated numbers/names, or "all"):'
    for ($i = 0; $i -lt $script:ValidTools.Count; $i++) {
        $t = $script:ValidTools[$i]
        $mark = if ($detected -contains $t) { ' [detected]' } else { '' }
        Write-Host ("  {0}) {1}{2}" -f ($i + 1), $t, $mark)
    }
    $defaultLabel = $detected -join ','
    try {
        $answer = Read-Host "Press Enter for default [$defaultLabel]"
    } catch {
        return $detected
    }
    return Parse-ToolSelection -RawInput $answer -DefaultTools $detected
}

function Read-TrackingManifest {
    param([string]$TargetDir)
    $manifestPath = Join-Path $TargetDir $script:ManifestFileName
    $entries = @()
    if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
        $lines = [System.IO.File]::ReadAllLines($manifestPath)
        foreach ($rawLine in $lines) {
            $line = $rawLine.Trim()
            if ($line -and $line.Contains(':')) {
                $entries += $line
            }
        }
    }
    return $entries
}

function Write-TrackingManifest {
    param(
        [string]$TargetDir,
        [string[]]$Entries
    )
    $manifestPath = Join-Path $TargetDir $script:ManifestFileName
    $unique = @($Entries | Sort-Object -Unique)
    if ($unique.Count -eq 0) {
        if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
            Remove-Item -LiteralPath $manifestPath -Force
        }
        return
    }
    Ensure-Directory -Path $TargetDir
    $content = ($unique -join "`n") + "`n"
    [System.IO.File]::WriteAllText($manifestPath, $content, $script:Utf8NoBom)
}

function Get-ImmediateSkillDirs {
    param([string]$BaseDir)
    $found = @()
    if (-not (Test-Path -LiteralPath $BaseDir -PathType Container)) {
        return $found
    }
    $dirs = Get-ChildItem -LiteralPath $BaseDir -Directory | Sort-Object Name
    foreach ($d in $dirs) {
        $skillMd = Join-Path $d.FullName 'SKILL.md'
        if (Test-Path -LiteralPath $skillMd -PathType Leaf) {
            $found += $d
        }
    }
    return $found
}

function Get-RecursiveSkillDirs {
    param([string]$BaseDir)
    $found = @()
    if (-not (Test-Path -LiteralPath $BaseDir -PathType Container)) {
        return $found
    }
    $seenNames = @{}
    $allFiles = Get-ChildItem -LiteralPath $BaseDir -Filter 'SKILL.md' -File -Recurse | Sort-Object FullName
    foreach ($f in $allFiles) {
        $rel = $f.FullName.Substring($BaseDir.Length).TrimStart('\', '/')
        $segments = $rel -split '[\\/]'
        $isHidden = $false
        for ($i = 0; $i -lt ($segments.Count - 1); $i++) {
            if ($segments[$i].StartsWith('.')) {
                $isHidden = $true
                break
            }
        }
        if ($isHidden) {
            continue
        }
        $parentDir = $f.Directory
        if (-not $seenNames.ContainsKey($parentDir.Name)) {
            $seenNames[$parentDir.Name] = $true
            $found += $parentDir
        } else {
            Write-Warn "Duplicate skill name '$($parentDir.Name)' found at $($parentDir.FullName); keeping first."
        }
    }
    return $found
}

function Resolve-ImpeccableSkillDir {
    param(
        [string]$RepoRoot,
        [string]$ToolId
    )
    $preferred = '.agents/skills/impeccable'
    switch ($ToolId) {
        'antigravity' { $preferred = '.agent/skills/impeccable' }
        'claude'      { $preferred = '.claude/skills/impeccable' }
        'cursor'      { $preferred = '.cursor/skills/impeccable' }
        'gemini'      { $preferred = '.gemini/skills/impeccable' }
        'copilot'     { $preferred = '.github/skills/impeccable' }
        default       { $preferred = '.agents/skills/impeccable' }
    }
    $candidates = @($preferred, '.agents/skills/impeccable', '.claude/skills/impeccable')
    foreach ($cand in $candidates) {
        $parts = $cand.Split('/')
        $full = Join-PathMulti (@($RepoRoot) + $parts)
        $skillMd = Join-Path $full 'SKILL.md'
        if (Test-Path -LiteralPath $skillMd -PathType Leaf) {
            return (Get-Item -LiteralPath $full)
        }
    }
    return $null
}

function Get-PluginTemplateFile {
    param(
        [string]$AssetRoot,
        [string]$PluginName,
        [string]$RelativePath
    )
    $parts = @($AssetRoot, 'templates', 'antigravity', $PluginName) + ($RelativePath.Split('/'))
    return (Join-PathMulti $parts)
}

function Stage-PackForTarget {
    param(
        [object]$Pack,
        [string]$RepoRoot,
        [string]$AssetRoot,
        [string]$Format,
        [string]$ToolId,
        [string]$StageDir
    )
    Remove-DirectorySafe -Path $StageDir
    Ensure-Directory -Path $StageDir
    $installedNames = @()
    $skillCount = 0

    if ($Format -eq 'antigravity_plugins') {
        if ($Pack.Mode -eq 'anthropic_split') {
            $srcBase = Join-PathMulti (@($RepoRoot) + ($Pack.SourcePath.Split('/')))
            $allSkills = @(Get-ImmediateSkillDirs -BaseDir $srcBase)
            if ($allSkills.Count -eq 0) {
                throw "No skills found for $($Pack.Id) in $srcBase"
            }
            $docFilter = @($Pack.FilterList.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
            $docSkills = @()
            $exampleSkills = @()
            foreach ($s in $allSkills) {
                if ($docFilter -contains $s.Name) {
                    $docSkills += $s
                } else {
                    $exampleSkills += $s
                }
            }
            $pluginGroups = @(
                [pscustomobject]@{ Name = 'document-skills'; Skills = $docSkills },
                [pscustomobject]@{ Name = 'example-skills'; Skills = $exampleSkills }
            )
            foreach ($grp in $pluginGroups) {
                if ($grp.Skills.Count -eq 0) { continue }
                $pluginDir = Join-Path $StageDir $grp.Name
                $skillsDir = Join-Path $pluginDir 'skills'
                Ensure-Directory -Path $skillsDir
                $tplJson = Get-PluginTemplateFile -AssetRoot $AssetRoot -PluginName $grp.Name -RelativePath 'plugin.json'
                if (Test-Path -LiteralPath $tplJson -PathType Leaf) {
                    Copy-Item -LiteralPath $tplJson -Destination (Join-Path $pluginDir 'plugin.json') -Force
                }
                foreach ($s in $grp.Skills) {
                    Copy-DirectoryExact -Source $s.FullName -Destination (Join-Path $skillsDir $s.Name)
                    $skillCount++
                }
                $installedNames += $grp.Name
            }
        } elseif ($Pack.Mode -eq 'superpowers_plugin') {
            $pluginName = $Pack.AntigravityPlugin
            $pluginDir = Join-Path $StageDir $pluginName
            Ensure-Directory -Path $pluginDir
            Copy-DirectoryContents -Source $RepoRoot -Destination $pluginDir -ExcludeNames @('.git', '.github', 'tests', 'node_modules')
            $tplJson = Get-PluginTemplateFile -AssetRoot $AssetRoot -PluginName $pluginName -RelativePath 'plugin.json'
            if (Test-Path -LiteralPath $tplJson -PathType Leaf) {
                Copy-Item -LiteralPath $tplJson -Destination (Join-Path $pluginDir 'plugin.json') -Force
            }
            $tplHooksJson = Get-PluginTemplateFile -AssetRoot $AssetRoot -PluginName $pluginName -RelativePath 'hooks.json'
            if (Test-Path -LiteralPath $tplHooksJson -PathType Leaf) {
                Copy-Item -LiteralPath $tplHooksJson -Destination (Join-Path $pluginDir 'hooks.json') -Force
            }
            $tplHookSh = Get-PluginTemplateFile -AssetRoot $AssetRoot -PluginName $pluginName -RelativePath 'hooks/session-start-jetski.sh'
            if (Test-Path -LiteralPath $tplHookSh -PathType Leaf) {
                $destHooksDir = Join-Path $pluginDir 'hooks'
                Ensure-Directory -Path $destHooksDir
                Copy-Item -LiteralPath $tplHookSh -Destination (Join-Path $destHooksDir 'session-start-jetski.sh') -Force
            }
            $spSkills = @(Get-ImmediateSkillDirs -BaseDir (Join-Path $pluginDir 'skills'))
            if ($spSkills.Count -eq 0) {
                throw "No skills found in superpowers plugin at $pluginDir\skills"
            }
            $skillCount = $spSkills.Count
            $installedNames += $pluginName
        } else {
            $pluginName = $Pack.AntigravityPlugin
            $pluginDir = Join-Path $StageDir $pluginName
            $skillsDir = Join-Path $pluginDir 'skills'
            Ensure-Directory -Path $skillsDir
            $tplJson = Get-PluginTemplateFile -AssetRoot $AssetRoot -PluginName $pluginName -RelativePath 'plugin.json'
            if (Test-Path -LiteralPath $tplJson -PathType Leaf) {
                Copy-Item -LiteralPath $tplJson -Destination (Join-Path $pluginDir 'plugin.json') -Force
            }
            $skills = @()
            if ($Pack.Mode -eq 'skills_dirs') {
                $candidates = $Pack.SourcePath.Split('|')
                foreach ($cand in $candidates) {
                    $full = Join-PathMulti (@($RepoRoot) + ($cand.Trim().Split('/')))
                    if (Test-Path -LiteralPath $full -PathType Container) {
                        $skills = @(Get-ImmediateSkillDirs -BaseDir $full)
                        if ($skills.Count -gt 0) { break }
                    }
                }
            } elseif ($Pack.Mode -eq 'recursive_skills') {
                $full = Join-PathMulti (@($RepoRoot) + ($Pack.SourcePath.Split('/')))
                $skills = @(Get-RecursiveSkillDirs -BaseDir $full)
            } elseif ($Pack.Mode -eq 'impeccable_tool') {
                $impDir = Resolve-ImpeccableSkillDir -RepoRoot $RepoRoot -ToolId 'antigravity'
                if ($impDir) { $skills = @($impDir) }
            }
            if ($skills.Count -eq 0) {
                throw "No skills found for $($Pack.Id) in $RepoRoot"
            }
            foreach ($s in $skills) {
                Copy-DirectoryExact -Source $s.FullName -Destination (Join-Path $skillsDir $s.Name)
                $skillCount++
            }
            $installedNames += $pluginName
        }
    } else {
        # flat_skills format
        $skills = @()
        if ($Pack.Mode -eq 'skills_dirs') {
            $candidates = $Pack.SourcePath.Split('|')
            foreach ($cand in $candidates) {
                $full = Join-PathMulti (@($RepoRoot) + ($cand.Trim().Split('/')))
                if (Test-Path -LiteralPath $full -PathType Container) {
                    $skills = @(Get-ImmediateSkillDirs -BaseDir $full)
                    if ($skills.Count -gt 0) { break }
                }
            }
        } elseif ($Pack.Mode -eq 'anthropic_split' -or $Pack.Mode -eq 'superpowers_plugin') {
            $full = Join-PathMulti (@($RepoRoot) + ($Pack.SourcePath.Split('/')))
            $skills = @(Get-ImmediateSkillDirs -BaseDir $full)
        } elseif ($Pack.Mode -eq 'recursive_skills') {
            $full = Join-PathMulti (@($RepoRoot) + ($Pack.SourcePath.Split('/')))
            $skills = @(Get-RecursiveSkillDirs -BaseDir $full)
        } elseif ($Pack.Mode -eq 'impeccable_tool') {
            $impDir = Resolve-ImpeccableSkillDir -RepoRoot $RepoRoot -ToolId $ToolId
            if ($impDir) { $skills = @($impDir) }
        }
        if ($skills.Count -eq 0) {
            throw "No skills found for $($Pack.Id) in $RepoRoot"
        }
        foreach ($s in $skills) {
            Copy-DirectoryExact -Source $s.FullName -Destination (Join-Path $StageDir $s.Name)
            $installedNames += $s.Name
            $skillCount++
        }
    }

    return [pscustomobject]@{
        Names      = $installedNames
        SkillCount = $skillCount
    }
}

function Invoke-UninstallTarget {
    param(
        [string]$TargetDir,
        [string]$Label,
        [string[]]$PackIds,
        [bool]$IsDryRun
    )
    $existing = @(Read-TrackingManifest -TargetDir $TargetDir)
    if ($existing.Count -eq 0) {
        Write-Info "Nothing tracked to uninstall in $TargetDir ($Label)"
        return
    }
    $keep = @()
    $removed = 0
    foreach ($entry in $existing) {
        $sep = $entry.IndexOf(':')
        $entryPack = $entry.Substring(0, $sep)
        $entryDir = $entry.Substring($sep + 1)
        if ($PackIds -contains $entryPack) {
            $fullPath = Join-Path $TargetDir $entryDir
            if ($IsDryRun) {
                Write-Info "[DRY-RUN] Would remove $fullPath ($entry)"
            } else {
                Remove-DirectorySafe -Path $fullPath
            }
            $removed++
        } else {
            $keep += $entry
        }
    }
    if ($IsDryRun) {
        Write-Info "[DRY-RUN] Would remove $removed managed item(s) from $TargetDir ($Label)"
    } else {
        Write-TrackingManifest -TargetDir $TargetDir -Entries $keep
        Write-Ok "Removed $removed managed item(s) from $TargetDir ($Label)"
    }
}

$tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('six-skills-' + [guid]::NewGuid().ToString('N'))
try {
    $assetRoot = Resolve-InstallerAssetRoot -TempRoot $tempRoot -RepoSlug $Repo -Branch $Ref
    $allPacks = @(Read-SourcesManifest -ManifestPath (Join-Path $assetRoot 'sources.tsv'))

    if ($List) {
        Write-Output ''
        Write-Output 'Available skill packs:'
        Write-Output ("{0,-22} {1,-36} {2,-40} {3}" -f 'ID', 'DISPLAY NAME', 'UPSTREAM REPO', 'MODE')
        Write-Output ("{0,-22} {1,-36} {2,-40} {3}" -f '----------------------', '------------------------------------', '----------------------------------------', '------------------')
        foreach ($p in $allPacks) {
            Write-Output ("{0,-22} {1,-36} {2,-40} {3}" -f $p.Id, $p.DisplayName, $p.Repo, $p.Mode)
        }
        exit 0
    }

    # Filter packs by -Only
    $selectedPacks = $allPacks
    $joinedOnly = ($Only | Where-Object { $_ }) -join ','
    if ($joinedOnly) {
        $wantedIds = @($joinedOnly -split '[,\s]+' | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ })
        $validPackIds = @($allPacks | ForEach-Object { $_.Id })
        foreach ($wid in $wantedIds) {
            if ($validPackIds -notcontains $wid) {
                throw "Unknown pack '$wid'. Valid packs: $($validPackIds -join ', ')"
            }
        }
        $selectedPacks = @($allPacks | Where-Object { $wantedIds -contains $_.Id })
    }
    $selectedPackIds = @($selectedPacks | ForEach-Object { $_.Id })

    # Select target AI tools
    $selectedToolIds = @(Select-Tools -ToolsArg $Tools -AssumeYes ([bool]$Yes) -BaseHome $HomeDir)
    $scopeLabel = if ($Project) { 'project' } else { 'global' }

    # Deduplicate identical (Format, Path) destinations while remembering tool names
    $targets = @()
    $targetMap = @{}
    foreach ($tid in $selectedToolIds) {
        $cfg = Get-ToolConfig -ToolId $tid -IsProjectScope ([bool]$Project) -BaseHome $HomeDir -BaseWork $WorkDir
        $key = $cfg.Format + '|' + $cfg.Path.ToLowerInvariant()
        if ($targetMap.ContainsKey($key)) {
            $targetMap[$key].ToolNames += $tid
        } else {
            $obj = [pscustomobject]@{
                Key       = $key
                Format    = $cfg.Format
                Path      = $cfg.Path
                PrimaryId = $tid
                ToolNames = @($tid)
            }
            $targetMap[$key] = $obj
            $targets += $obj
        }
    }

    Write-Host ''
    Write-Host "Six AI Skills Installer (scope: $scopeLabel)"
    Write-Host "Target tools: $($selectedToolIds -join ', ')"
    Write-Host "Skill packs:  $($selectedPackIds -join ', ')"
    if ($DryRun) {
        Write-Host 'Mode:         DRY RUN (no files will be modified)'
    }

    if ($Uninstall) {
        foreach ($t in $targets) {
            Invoke-UninstallTarget -TargetDir $t.Path -Label ($t.ToolNames -join ', ') -PackIds $selectedPackIds -IsDryRun ([bool]$DryRun)
        }
        exit 0
    }

    if ($DryRun) {
        foreach ($t in $targets) {
            Write-Info "[DRY-RUN] Would install $($selectedPacks.Count) pack(s) into $($t.Path) ($($t.ToolNames -join ', '), format: $($t.Format))"
        }
        exit 0
    }

    $cacheDir = Join-Path $tempRoot 'cache'
    $stageRoot = Join-Path $tempRoot 'stage'
    Ensure-Directory -Path $stageRoot

    $repoRoots = @{}
    foreach ($pack in $selectedPacks) {
        if (-not $repoRoots.ContainsKey($pack.Id)) {
            $repoRoots[$pack.Id] = Get-RepoArchiveRoot -RepoSlug $pack.Repo -Branch $pack.Branch -CacheDir $cacheDir -ArchiveBase $ArchiveBaseUrl
        }
    }

    Write-Host ''
    $hasUiUx = $selectedPackIds -contains 'ui-ux-pro-max'
    $hasImpeccable = $selectedPackIds -contains 'impeccable'
    $hasClaudeOrCursor = ($selectedToolIds -contains 'claude') -or ($selectedToolIds -contains 'cursor')

    foreach ($t in $targets) {
        $label = $t.ToolNames -join ', '
        Ensure-Directory -Path $t.Path
        $existingEntries = @(Read-TrackingManifest -TargetDir $t.Path)
        $preservedEntries = @()
        $oldDirsByPack = @{}
        foreach ($entry in $existingEntries) {
            $sep = $entry.IndexOf(':')
            $ePack = $entry.Substring(0, $sep)
            $eDir = $entry.Substring($sep + 1)
            if ($selectedPackIds -contains $ePack) {
                if (-not $oldDirsByPack.ContainsKey($ePack)) {
                    $oldDirsByPack[$ePack] = @()
                }
                $oldDirsByPack[$ePack] += $eDir
            } else {
                $preservedEntries += $entry
            }
        }

        $newEntries = @()
        $totalSkills = 0
        $totalItems = 0

        foreach ($pack in $selectedPacks) {
            $stageDir = Join-Path $stageRoot ($pack.Id + '_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
            $staged = Stage-PackForTarget -Pack $pack -RepoRoot $repoRoots[$pack.Id] -AssetRoot $assetRoot -Format $t.Format -ToolId $t.PrimaryId -StageDir $stageDir

            # Remove previously tracked items for this pack before placing updated ones
            if ($oldDirsByPack.ContainsKey($pack.Id)) {
                foreach ($oldDir in $oldDirsByPack[$pack.Id]) {
                    Remove-DirectorySafe -Path (Join-Path $t.Path $oldDir)
                }
            }

            foreach ($name in $staged.Names) {
                Copy-DirectoryExact -Source (Join-Path $stageDir $name) -Destination (Join-Path $t.Path $name)
                $newEntries += ($pack.Id + ':' + $name)
                $totalItems++
            }
            $totalSkills += $staged.SkillCount
            Remove-DirectorySafe -Path $stageDir
        }

        Write-TrackingManifest -TargetDir $t.Path -Entries ($preservedEntries + $newEntries)
        Write-Ok "Installed $totalItems item(s) ($totalSkills skills) into $($t.Path) ($label)"
    }

    Write-Host ''
    Write-Host 'Installation complete!' -ForegroundColor Green
    if ($selectedToolIds -contains 'antigravity' -and -not $Project) {
        Write-Host '  - Antigravity: reload or check Plugins page to toggle each of the 7 plugins.'
    }
    if ($hasUiUx) {
        Write-Host '  - Optional: ui-ux-pro-max search scripts use Python 3 (python --version).'
    }
    if ($hasImpeccable -and $hasClaudeOrCursor) {
        Write-Host '  - Optional: For Impeccable native edit hooks on Claude/Cursor, run: npx impeccable install'
    }
} finally {
    Remove-DirectorySafe -Path $tempRoot
}
