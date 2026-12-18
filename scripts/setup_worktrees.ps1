#Requires -Version 7.0
[CmdletBinding()]
param(
    [switch]$DryRun,
    [string]$BaseRef = "contracts-v1.0.0",
    [string]$RepoRoot = "",
    [string]$WorktreeParent = ""
)
Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Fail([string]$Msg) { [Console]::Error.WriteLine("[FAIL] $Msg"); exit 1 }

function Resolve-ExistingDir([string]$RawPath, [string]$Label) {
    if ([string]::IsNullOrWhiteSpace($RawPath) -or -not (Test-Path -LiteralPath $RawPath -PathType Container)) { Fail "$Label not found: $RawPath" }
    return (Resolve-Path -LiteralPath $RawPath).ProviderPath
}

function Normalize-PathKey([string]$PathStr) {
    $norm = [System.IO.Path]::TrimEndingDirectorySeparator([System.IO.Path]::GetFullPath($PathStr))
    return $(if ($IsWindows) { $norm.ToLowerInvariant() } else { $norm })
}

function Invoke-Git([string]$Root, [string[]]$GitArgs) {
    $prevEap, $hasNat = $ErrorActionPreference, (Test-Path Variable:PSNativeCommandUseErrorActionPreference)
    $prevNat = if ($hasNat) { $PSNativeCommandUseErrorActionPreference } else { $false }
    try {
        $ErrorActionPreference = "Continue"
        if ($hasNat) { $PSNativeCommandUseErrorActionPreference = $false }
        $raw = & git -C $Root @GitArgs 2>&1
        return [pscustomobject]@{ Code = $LASTEXITCODE; Text = (($raw | Out-String).Trim()) }
    } finally {
        $ErrorActionPreference = $prevEap
        if ($hasNat) { $PSNativeCommandUseErrorActionPreference = $prevNat }
    }
}

function Build-StatusSeed([hashtable]$Lane, [string]$ShortSha) {
    $today = (Get-Date).ToString("yyyy-MM-dd")
    $lines = @(
        "# $($Lane.File -replace '\.md$', '') Status — Wave 1 (Updated: $today)"
        "- **Owner / Scope:** ``$($Lane.Id)`` — $($Lane.Title)"
        "- **Branch / Head:** ``$($Lane.Branch)`` @ ``$ShortSha``"
        "- **Gate Result:** ``python scripts/gate_local.py --strict --lane=$($Lane.Id)`` → PENDING"
        "- **Completed Units:** None"
        "- **In Progress / Blockers:** Ready for Wave 1 per ``docs/lanes/$($Lane.File)``"
        "- **Contract Change Requests (``CR``):** None"
        "- **Out-of-Scope Debt Spotted:** None"
    )
    return ($lines -join "`n") + "`n"
}

if ([string]::IsNullOrWhiteSpace($BaseRef) -or $BaseRef.StartsWith("-")) { Fail "Invalid BaseRef: '$BaseRef'" }
$RepoRoot = Resolve-ExistingDir ($(if ([string]::IsNullOrWhiteSpace($RepoRoot)) { Split-Path -Parent $PSScriptRoot } else { $RepoRoot })) "RepoRoot"
$WorktreeParent = Resolve-ExistingDir ($(if ([string]::IsNullOrWhiteSpace($WorktreeParent)) { Split-Path -Parent $RepoRoot } else { $WorktreeParent })) "WorktreeParent"

$repoKey, $parentKey, $sep = (Normalize-PathKey $RepoRoot), (Normalize-PathKey $WorktreeParent), [System.IO.Path]::DirectorySeparatorChar
if ($parentKey -eq $repoKey -or $parentKey.StartsWith("$repoKey$sep")) { Fail "WorktreeParent cannot equal or nest inside RepoRoot: $WorktreeParent" }

$inGit = Invoke-Git $RepoRoot @("rev-parse", "--is-inside-work-tree")
if ($inGit.Code -ne 0 -or $inGit.Text -ne "true" -or -not (Test-Path -LiteralPath (Join-Path $RepoRoot ".git") -PathType Container)) { Fail "Not a primary git repository root: $RepoRoot" }

$curBranch = Invoke-Git $RepoRoot @("rev-parse", "--abbrev-ref", "HEAD")
if ($curBranch.Code -ne 0) { Fail "Cannot resolve current branch: $($curBranch.Text)" }
if ($curBranch.Text -ne "main") {
    if ($DryRun) { Write-Output "[DRY-RUN][PENDING] Current branch is '$($curBranch.Text)' (must be 'main' for live run)." }
    else { Fail "Must run from 'main' branch (current: '$($curBranch.Text)')." }
}
$status = Invoke-Git $RepoRoot @("status", "--porcelain")
if ($status.Code -ne 0) { Fail "git status failed: $($status.Text)" }
if (-not [string]::IsNullOrWhiteSpace($status.Text)) {
    if ($DryRun) { Write-Output "[DRY-RUN][PENDING] Working tree has uncommitted changes (must be clean for live run)." }
    else { Fail "Working tree is not clean; commit or stash changes before running setup_worktrees.ps1." }
}
$refCheck = Invoke-Git $RepoRoot @("rev-parse", "--verify", "--quiet", "${BaseRef}^{commit}")
if ($refCheck.Code -ne 0) {
    if ($DryRun) { $shortSha = "<pending-$BaseRef>"; Write-Output "[DRY-RUN][PENDING] BaseRef '$BaseRef' not found yet (create tag before live run)." }
    else { Fail "BaseRef '$BaseRef' does not exist; create tag '$BaseRef' first." }
} else {
    $shortRes = Invoke-Git $RepoRoot @("rev-parse", "--short", "${BaseRef}^{commit}")
    if ($shortRes.Code -ne 0 -or $shortRes.Text -notmatch '^[0-9a-f]{7,40}$') { Fail "Cannot resolve clean short SHA for '$BaseRef': $($shortRes.Text)" }
    $shortSha = $shortRes.Text
}

$lanes = @(
    @{ Id = "AG-1"; Dir = "wt-backend"; Branch = "lane/backend";        File = "LANE_BACKEND.md"; Title = "Backend & VN Data (M09)" }
    @{ Id = "AG-2"; Dir = "wt-core";    Branch = "lane/core-rust";      File = "LANE_CORE.md";    Title = "Shared Rust Core & BLE V2 (M02..M08)" }
    @{ Id = "AG-3"; Dir = "wt-ios";     Branch = "lane/mobile-ios";     File = "LANE_IOS.md";     Title = "Mobile iOS & Adapters (M10)" }
    @{ Id = "AG-4"; Dir = "wt-android"; Branch = "lane/mobile-android"; File = "LANE_ANDROID.md"; Title = "Mobile Android & Adapters (M11)" }
    @{ Id = "AG-5"; Dir = "wt-watches"; Branch = "lane/watches-v1";     File = "LANE_WATCHES.md"; Title = "RTOS Watches v1.0 (M12, M13, M15)" }
)
$wtList = Invoke-Git $RepoRoot @("worktree", "list", "--porcelain")
if ($wtList.Code -ne 0) { Fail "git worktree list failed: $($wtList.Text)" }
$regPaths = @($wtList.Text -split "`r?`n" | Where-Object { $_ -like "worktree *" } | ForEach-Object { Normalize-PathKey $_.Substring(9).Trim() })
$refList = Invoke-Git $RepoRoot @("for-each-ref", "--format=%(refname)", "refs/heads/lane", "refs/heads/lane/*")
if ($refList.Code -ne 0) { Fail "git for-each-ref failed: $($refList.Text)" }
$existingRefs = @($refList.Text -split "`r?`n" | Where-Object { $_ })

foreach ($lane in $lanes) {
    $wtPath, $refName = (Join-Path $WorktreeParent $lane.Dir), "refs/heads/$($lane.Branch)"
    if (Test-Path -LiteralPath $wtPath) { Fail "Target worktree directory already exists: $wtPath" }
    if ($regPaths -contains (Normalize-PathKey $wtPath)) { Fail "Target worktree path already registered (run git worktree prune): $wtPath" }
    if ($existingRefs | Where-Object { $_ -eq "refs/heads/lane" -or $_ -eq $refName -or $_.StartsWith("$refName/") }) { Fail "Target branch or D/F ref conflict already exists: $($lane.Branch)" }
}

$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
foreach ($lane in $lanes) {
    $wtPath = Join-Path $WorktreeParent $lane.Dir
    $statusRel, $seedPath, $seedText = "shared_status/$($lane.File)", (Join-Path $wtPath "shared_status" $lane.File), (Build-StatusSeed $lane $shortSha)
    if ($DryRun) { Write-Output "[DRY-RUN] git -C `"$RepoRoot`" worktree add `"$wtPath`" -b $($lane.Branch) $BaseRef"; Write-Output "[DRY-RUN] seed $statusRel -> $seedPath ($(($seedText -split "`n").Count - 1) lines <= 100L)"; continue }
    $add = Invoke-Git $RepoRoot @("worktree", "add", $wtPath, "-b", $lane.Branch, $BaseRef)
    if ($add.Code -ne 0) { Fail "git worktree add failed for $($lane.Id): $($add.Text)" }
    if (Test-Path -LiteralPath $seedPath) { Fail "Seed target already exists in worktree: $seedPath" }
    [System.IO.Directory]::CreateDirectory((Split-Path -Parent $seedPath)) | Out-Null
    [System.IO.File]::WriteAllText($seedPath, $seedText, $utf8NoBom)
    Write-Output "[OK] $($lane.Id): $wtPath ($($lane.Branch) @ $shortSha) + seeded $statusRel"
}
Write-Output ($(if ($DryRun) { "[DRY-RUN] Planned 5 parallel worktrees from $BaseRef (0 mutations performed)." } else { "[OK] Created 5 parallel worktrees from $BaseRef ($shortSha)." }))
