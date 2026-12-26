$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$installerPs1 = Join-Path $repoRoot 'install.ps1'
$installerSh = Join-Path $repoRoot 'install.sh'
$sourcesTsv = Join-Path $repoRoot 'sources.tsv'
$templatesDir = Join-Path $repoRoot 'templates\antigravity'
$workflowYml = Join-Path $repoRoot '.github\workflows\verify-upstream.yml'
$hookSh = Join-Path $repoRoot 'templates\antigravity\superpowers\hooks\session-start-jetski.sh'

$script:Passed = 0
function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) {
        throw "ASSERTION FAILED: $Message"
    }
    $script:Passed++
    Write-Host "[PASS] $Message" -ForegroundColor Green
}

Write-Host '=== 1. Static Checks ===' -ForegroundColor Cyan

# PowerShell syntax check
$tokens = $null
$parseErrors = $null
[System.Management.Automation.Language.Parser]::ParseFile($installerPs1, [ref]$tokens, [ref]$parseErrors) | Out-Null
Assert-True ($parseErrors.Count -eq 0) "install.ps1 parses cleanly (errors: $($parseErrors.Count))"

# Pure ASCII check for install.ps1
$psBytes = [System.IO.File]::ReadAllBytes($installerPs1)
$nonAsciiCount = @($psBytes | Where-Object { $_ -gt 127 }).Count
Assert-True ($nonAsciiCount -eq 0) "install.ps1 is 100% pure ASCII (non-ASCII bytes: $nonAsciiCount)"

# LF line ending check
foreach ($lfFile in @($installerSh, $sourcesTsv, $hookSh, $workflowYml)) {
    $bytes = [System.IO.File]::ReadAllBytes($lfFile)
    $crCount = @($bytes | Where-Object { $_ -eq 13 }).Count
    $name = Split-Path -Leaf $lfFile
    Assert-True ($crCount -eq 0) "$name uses LF line endings only (CR bytes: $crCount)"
}

# sources.tsv structure check
$tsvLines = @([System.IO.File]::ReadAllLines($sourcesTsv) | Where-Object { $_.Trim() -ne '' })
Assert-True ($tsvLines.Count -eq 7) "sources.tsv has 1 header + 6 data rows (found $($tsvLines.Count))"
foreach ($line in $tsvLines) {
    $cols = $line.Split("`t")
    if ($cols.Count -ne 8) {
        throw "sources.tsv row does not have 8 columns: $line"
    }
}
Assert-True ($true) 'All sources.tsv rows have exactly 8 tab-separated columns'

# Template JSON validity check
$jsonFiles = @(Get-ChildItem -Path $templatesDir -Filter '*.json' -Recurse)
Assert-True ($jsonFiles.Count -eq 8) "Expected 8 JSON template files (7 plugin.json + 1 hooks.json), found $($jsonFiles.Count)"
foreach ($jf in $jsonFiles) {
    $parsed = Get-Content -LiteralPath $jf.FullName -Raw | ConvertFrom-Json
    Assert-True ($null -ne $parsed) "Valid JSON: $($jf.FullName.Substring($repoRoot.Length + 1))"
}

# Check bash -n if bash exists on PATH
$bashCmd = $null
try {
    $bashCmd = Get-Command bash -ErrorAction SilentlyContinue
} catch {
    $bashCmd = $null
}
if ($bashCmd) {
    & $bashCmd.Source -n $installerSh
    Assert-True ($LASTEXITCODE -eq 0) 'bash -n install.sh succeeded'
    & $bashCmd.Source -n $hookSh
    Assert-True ($LASTEXITCODE -eq 0) 'bash -n session-start-jetski.sh succeeded'
} else {
    Write-Host '[SKIP] bash not available on PATH; bash -n will run in CI' -ForegroundColor Yellow
}

Write-Host ''
Write-Host '=== 2. Build Mock Upstream Archives ===' -ForegroundColor Cyan

$tmpBase = Join-Path $repoRoot '.test-tmp'
if (Test-Path -LiteralPath $tmpBase) {
    Remove-Item -LiteralPath $tmpBase -Recurse -Force
}
$mockSrc = Join-Path $tmpBase 'src'
$mockZips = Join-Path $tmpBase 'zips'
New-Item -ItemType Directory -Path $mockSrc, $mockZips -Force | Out-Null

Add-Type -AssemblyName System.IO.Compression.FileSystem

function New-MockSkill {
    param([string]$Root, [string]$RelPath, [string]$SkillName, [string]$Tag = 'default')
    $dir = Join-Path $Root $RelPath
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $content = "---`nname: $SkillName`ndescription: Mock skill ($Tag)`n---`n# $SkillName ($Tag)`n"
    [System.IO.File]::WriteAllText((Join-Path $dir 'SKILL.md'), $content, (New-Object System.Text.UTF8Encoding($false)))
}

function Compress-MockRepo {
    param([string]$Key, [string]$FolderPath)
    $zipPath = Join-Path $mockZips ($Key + '.zip')
    [System.IO.Compression.ZipFile]::CreateFromDirectory($FolderPath, $zipPath, [System.IO.Compression.CompressionLevel]::Fastest, $true)
}

# 1) nextlevelbuilder/ui-ux-pro-max-skill
$r1 = Join-Path $mockSrc 'ui-ux-pro-max-skill-main'
New-MockSkill $r1 '.claude\skills\ui-ux-pro-max' 'ui-ux-pro-max'
New-MockSkill $r1 '.claude\skills\design-system' 'design-system'
Compress-MockRepo 'nextlevelbuilder__ui-ux-pro-max-skill' $r1

# 2) anthropics/skills
$r2 = Join-Path $mockSrc 'skills-main'
foreach ($d in @('docx', 'pdf', 'pptx', 'xlsx')) {
    New-MockSkill $r2 "skills\$d" $d 'doc'
}
foreach ($e in @('frontend-design', 'mcp-builder', 'skill-creator')) {
    New-MockSkill $r2 "skills\$e" $e 'example'
}
Compress-MockRepo 'anthropics__skills' $r2

# 3) forrestchang/andrej-karpathy-skills
$r3 = Join-Path $mockSrc 'andrej-karpathy-skills-main'
New-MockSkill $r3 'skills\karpathy-guidelines' 'karpathy-guidelines'
Compress-MockRepo 'forrestchang__andrej-karpathy-skills' $r3

# 4) obra/superpowers
$r4 = Join-Path $mockSrc 'superpowers-main'
New-MockSkill $r4 'skills\brainstorming' 'brainstorming'
New-MockSkill $r4 'skills\using-superpowers' 'using-superpowers'
New-Item -ItemType Directory -Path (Join-Path $r4 'tests') -Force | Out-Null
[System.IO.File]::WriteAllText((Join-Path $r4 'tests\ignore.txt'), 'skip')
[System.IO.File]::WriteAllText((Join-Path $r4 'plugin.json'), '{"name":"upstream-superpowers"}')
Compress-MockRepo 'obra__superpowers' $r4

# 5) mattpocock/skills (nested engineering/ & productivity/)
$r5 = Join-Path $mockSrc 'skills-matt-main'
New-MockSkill $r5 'skills\engineering\tdd' 'tdd'
New-MockSkill $r5 'skills\engineering\code-review' 'code-review'
New-MockSkill $r5 'skills\productivity\grill-me' 'grill-me'
New-MockSkill $r5 'skills\.hidden\should-skip' 'should-skip'
Compress-MockRepo 'mattpocock__skills' $r5

# 6) pbakaus/impeccable (per-tool prebuilt dirs)
$r6 = Join-Path $mockSrc 'impeccable-main'
New-MockSkill $r6 '.agent\skills\impeccable' 'impeccable' 'tag-antigravity'
New-MockSkill $r6 '.claude\skills\impeccable' 'impeccable' 'tag-claude'
New-MockSkill $r6 '.cursor\skills\impeccable' 'impeccable' 'tag-cursor'
New-MockSkill $r6 '.gemini\skills\impeccable' 'impeccable' 'tag-gemini'
New-MockSkill $r6 '.github\skills\impeccable' 'impeccable' 'tag-copilot'
New-MockSkill $r6 '.agents\skills\impeccable' 'impeccable' 'tag-agents'
Compress-MockRepo 'pbakaus__impeccable' $r6

Write-Host ''
Write-Host '=== 3. Offline End-to-End Integration Tests ===' -ForegroundColor Cyan

# Test -List
$listOut = & $installerPs1 -List | Out-String
foreach ($id in @('ui-ux-pro-max', 'anthropic-skills', 'karpathy-guidelines', 'superpowers', 'mattpocock-skills', 'impeccable')) {
    Assert-True ($listOut.Contains($id)) "-List outputs pack id '$id'"
}

# Test -DryRun
$dryHome = Join-Path $tmpBase 'dry-home'
New-Item -ItemType Directory -Path $dryHome -Force | Out-Null
& $installerPs1 -Tools antigravity,claude -DryRun -Yes -HomeDir $dryHome -ArchiveBaseUrl $mockZips | Out-Null
$dryChildren = @(Get-ChildItem -Path $dryHome -Force)
Assert-True ($dryChildren.Count -eq 0) '-DryRun creates zero files in HomeDir'

# Test full global install across all tools
$fakeHome = Join-Path $tmpBase 'fake-home'
$fakeWork = Join-Path $tmpBase 'fake-work'
New-Item -ItemType Directory -Path $fakeHome, $fakeWork -Force | Out-Null

# Seed user-owned custom skill & plugin
$userSkillDir = Join-Path $fakeHome '.claude\skills\my-user-skill'
$userPluginDir = Join-Path $fakeHome '.gemini\config\plugins\my-user-plugin'
New-Item -ItemType Directory -Path $userSkillDir, $userPluginDir -Force | Out-Null
[System.IO.File]::WriteAllText((Join-Path $userSkillDir 'SKILL.md'), "---`nname: my-user-skill`n---")
[System.IO.File]::WriteAllText((Join-Path $userPluginDir 'plugin.json'), '{"name":"my-user-plugin"}')

# Seed stale tracked skill to verify update cleans orphans for that pack
$staleDir = Join-Path $fakeHome '.claude\skills\old-removed-skill'
New-Item -ItemType Directory -Path $staleDir -Force | Out-Null
[System.IO.File]::WriteAllText((Join-Path $staleDir 'SKILL.md'), 'stale')
[System.IO.File]::WriteAllText((Join-Path $fakeHome '.claude\skills\.six-skills-installed'), "mattpocock-skills:old-removed-skill`n")

& $installerPs1 -Tools antigravity,claude,cursor,codex,gemini,copilot,windsurf -Yes -HomeDir $fakeHome -WorkDir $fakeWork -ArchiveBaseUrl $mockZips

# Verify Antigravity 7 plugins
$agPluginsRoot = Join-Path $fakeHome '.gemini\config\plugins'
$expectedAg = @('ui-ux-pro-max', 'document-skills', 'example-skills', 'andrej-karpathy-skills', 'superpowers', 'mattpocock-skills', 'impeccable')
foreach ($p in $expectedAg) {
    Assert-True (Test-Path (Join-Path $agPluginsRoot "$p\plugin.json")) "Antigravity plugin '$p' has plugin.json"
}
Assert-True (Test-Path (Join-Path $agPluginsRoot 'document-skills\skills\docx\SKILL.md')) 'document-skills contains docx'
Assert-True (-not (Test-Path (Join-Path $agPluginsRoot 'document-skills\skills\frontend-design'))) 'document-skills excludes frontend-design'
Assert-True (Test-Path (Join-Path $agPluginsRoot 'example-skills\skills\frontend-design\SKILL.md')) 'example-skills contains frontend-design'
Assert-True (-not (Test-Path (Join-Path $agPluginsRoot 'example-skills\skills\docx'))) 'example-skills excludes docx'
Assert-True (Test-Path (Join-Path $agPluginsRoot 'mattpocock-skills\skills\tdd\SKILL.md')) 'mattpocock-skills flattens engineering/tdd'
Assert-True (Test-Path (Join-Path $agPluginsRoot 'mattpocock-skills\skills\grill-me\SKILL.md')) 'mattpocock-skills flattens productivity/grill-me'
Assert-True (-not (Test-Path (Join-Path $agPluginsRoot 'mattpocock-skills\skills\should-skip'))) 'mattpocock-skills skips hidden dirs'
Assert-True (Test-Path (Join-Path $agPluginsRoot 'superpowers\hooks.json')) 'superpowers has hooks.json'
Assert-True (Test-Path (Join-Path $agPluginsRoot 'superpowers\hooks\session-start-jetski.sh')) 'superpowers has hooks/session-start-jetski.sh'
Assert-True (-not (Test-Path (Join-Path $agPluginsRoot 'superpowers\tests'))) 'superpowers excludes tests/'
$agImp = Get-Content (Join-Path $agPluginsRoot 'impeccable\skills\impeccable\SKILL.md') -Raw
Assert-True ($agImp.Contains('tag-antigravity')) 'Antigravity impeccable came from .agent/skills/impeccable'

# Verify per-tool impeccable sources
$toolChecks = @(
    @{ Rel = '.claude\skills\impeccable\SKILL.md'; Tag = 'tag-claude'; Name = 'Claude' },
    @{ Rel = '.cursor\skills\impeccable\SKILL.md'; Tag = 'tag-cursor'; Name = 'Cursor' },
    @{ Rel = '.gemini\skills\impeccable\SKILL.md'; Tag = 'tag-gemini'; Name = 'Gemini' },
    @{ Rel = '.copilot\skills\impeccable\SKILL.md'; Tag = 'tag-copilot'; Name = 'Copilot (.github)' },
    @{ Rel = '.agents\skills\impeccable\SKILL.md'; Tag = 'tag-agents'; Name = 'Codex (.agents)' },
    @{ Rel = '.codeium\windsurf\skills\impeccable\SKILL.md'; Tag = 'tag-agents'; Name = 'Windsurf (.agents)' }
)
foreach ($tc in $toolChecks) {
    $raw = Get-Content (Join-Path $fakeHome $tc.Rel) -Raw
    Assert-True ($raw.Contains($tc.Tag)) "$($tc.Name) impeccable matches $($tc.Tag)"
}

# Verify stale tracked skill was cleaned up while user skill/plugin preserved
Assert-True (-not (Test-Path $staleDir)) 'Update removes stale tracked skill for updated pack'
Assert-True (Test-Path (Join-Path $userSkillDir 'SKILL.md')) 'Update preserves user skill in Claude'
Assert-True (Test-Path (Join-Path $userPluginDir 'plugin.json')) 'Update preserves user plugin in Antigravity'

# Verify full uninstall preserves user skill & plugin
& $installerPs1 -Tools antigravity,claude -Uninstall -Yes -HomeDir $fakeHome -ArchiveBaseUrl $mockZips
Assert-True (-not (Test-Path (Join-Path $agPluginsRoot 'superpowers'))) 'Uninstall removes Antigravity superpowers plugin'
Assert-True (-not (Test-Path (Join-Path $fakeHome '.claude\skills\brainstorming'))) 'Uninstall removes Claude brainstorming skill'
Assert-True (-not (Test-Path (Join-Path $fakeHome '.claude\skills\.six-skills-installed'))) 'Uninstall removes empty manifest file'
Assert-True (Test-Path (Join-Path $userSkillDir 'SKILL.md')) 'Uninstall preserves user skill in Claude'
Assert-True (Test-Path (Join-Path $userPluginDir 'plugin.json')) 'Uninstall preserves user plugin in Antigravity'

# Test selective -Only install & partial uninstall
$selHome = Join-Path $tmpBase 'sel-home'
New-Item -ItemType Directory -Path $selHome -Force | Out-Null
& $installerPs1 -Tools claude -Only mattpocock-skills,karpathy-guidelines -Yes -HomeDir $selHome -ArchiveBaseUrl $mockZips
Assert-True (Test-Path (Join-Path $selHome '.claude\skills\tdd\SKILL.md')) 'Selective install adds tdd'
Assert-True (Test-Path (Join-Path $selHome '.claude\skills\karpathy-guidelines\SKILL.md')) 'Selective install adds karpathy-guidelines'
Assert-True (-not (Test-Path (Join-Path $selHome '.claude\skills\brainstorming'))) 'Selective install skips superpowers'

& $installerPs1 -Tools claude -Only superpowers -Yes -HomeDir $selHome -ArchiveBaseUrl $mockZips
Assert-True (Test-Path (Join-Path $selHome '.claude\skills\brainstorming\SKILL.md')) 'Second selective install adds superpowers'
Assert-True (Test-Path (Join-Path $selHome '.claude\skills\tdd\SKILL.md')) 'Second selective install preserves tdd'

& $installerPs1 -Tools claude -Only superpowers -Uninstall -Yes -HomeDir $selHome -ArchiveBaseUrl $mockZips
Assert-True (-not (Test-Path (Join-Path $selHome '.claude\skills\brainstorming'))) 'Selective uninstall removes superpowers'
Assert-True (Test-Path (Join-Path $selHome '.claude\skills\tdd\SKILL.md')) 'Selective uninstall preserves mattpocock-skills'
Assert-True (Test-Path (Join-Path $selHome '.claude\skills\karpathy-guidelines\SKILL.md')) 'Selective uninstall preserves karpathy-guidelines'

# Test -Project scope
$projWork = Join-Path $tmpBase 'proj-work'
New-Item -ItemType Directory -Path $projWork -Force | Out-Null
& $installerPs1 -Tools antigravity,claude,copilot -Project -Yes -HomeDir $selHome -WorkDir $projWork -ArchiveBaseUrl $mockZips
Assert-True (Test-Path (Join-Path $projWork '.agents\skills\brainstorming\SKILL.md')) 'Project scope antigravity installs to .agents/skills'
Assert-True (Test-Path (Join-Path $projWork '.claude\skills\brainstorming\SKILL.md')) 'Project scope claude installs to .claude/skills'
$copilotProjImp = Get-Content (Join-Path $projWork '.github\skills\impeccable\SKILL.md') -Raw
Assert-True ($copilotProjImp.Contains('tag-copilot')) 'Project scope copilot pulls impeccable from .github/skills/impeccable'

# Test Invoke-Expression (simulating `irm ... | iex` under Set-StrictMode)
$selfPkgDir = Join-Path $mockSrc 'six-skills-installer-main'
New-Item -ItemType Directory -Path $selfPkgDir -Force | Out-Null
Copy-Item -LiteralPath $sourcesTsv -Destination (Join-Path $selfPkgDir 'sources.tsv') -Force
Copy-Item -LiteralPath (Join-Path $repoRoot 'templates') -Destination (Join-Path $selfPkgDir 'templates') -Recurse -Force
Compress-MockRepo 'jingoco-commits__six-skills-installer' $selfPkgDir

$iexHome = Join-Path $tmpBase 'iex-home'
New-Item -ItemType Directory -Path $iexHome -Force | Out-Null
$iexCmd = "`$env:SIX_SKILLS_YES='1'; `$env:SIX_SKILLS_TOOLS='antigravity'; `$env:SIX_SKILLS_HOME='$iexHome'; `$env:SIX_SKILLS_ARCHIVE_BASE='$mockZips'; Get-Content -LiteralPath '$installerPs1' -Raw | Invoke-Expression"
& powershell -NoProfile -ExecutionPolicy Bypass -Command $iexCmd
Assert-True ($LASTEXITCODE -eq 0) 'Invoke-Expression execution exits 0 cleanly'
foreach ($p in $expectedAg) {
    Assert-True (Test-Path (Join-Path $iexHome ".gemini\config\plugins\$p\plugin.json")) "Invoke-Expression installed Antigravity plugin '$p'"
}

# Clean up temp dir
Remove-Item -LiteralPath $tmpBase -Recurse -Force
Assert-True (-not (Test-Path $tmpBase)) 'Cleaned up .test-tmp directory'

Write-Host ''
Write-Host "ALL $($script:Passed) TESTS PASSED!" -ForegroundColor Green
