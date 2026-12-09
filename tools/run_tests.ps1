<#
.SYNOPSIS
    Parallel headless test runner for The Empty Crown (Calardia).
.DESCRIPTION
    Schedules independent Godot 4 headless test suites concurrently across CPU cores using
    Longest-Processing-Time-First (LPT) ordering.
    -Mode fast : Standard verification suites for combat, campaign, assets, and scene flows.
    -Mode full : Everything in -Mode fast PLUS sharded 5-tier AI ladder (test_ai_tiers.gd)
                 and randomized campaign invariants and a full year of AI border wars.
.EXAMPLE
    pwsh -File tools/run_tests.ps1
    pwsh -File tools/run_tests.ps1 -Mode full
    pwsh -File tools/run_tests.ps1 -Mode full -Jobs 16 -FuzzActions 400
#>
[CmdletBinding()]
param(
    [ValidateSet("fast", "full")]
    [string]$Mode = "fast",
    [int]$Jobs = 0,
    [int]$FuzzActions = 400,
    [string]$GodotPath = "E:\InfraSoftware\Godot\Godot_v4.7.2-stable_win64_console.exe"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if (-not (Test-Path $GodotPath)) {
    $cmd = Get-Command godot -ErrorAction SilentlyContinue
    if ($cmd) {
        $GodotPath = $cmd.Source
    } else {
        throw "Godot CLI not found at '$GodotPath' and not in PATH."
    }
}

if ($Jobs -le 0) {
    $cpu = [Environment]::ProcessorCount
    $Jobs = [math]::Min(16, [math]::Max(4, [int][math]::Floor($cpu / 2)))
}

# Ordered roughly slowest-first (LPT) so long jobs start at t=0 and short suites backfill idle cores.
$plan = [System.Collections.Generic.List[hashtable]]::new()

if ($Mode -eq "full") {
    $plan.Add(@{
        Name = "test_war_ai_sieges[year]"
        Script = "res://tests/test_war_ai_sieges.gd"
        Args = @("--year")
    })
    # Sharded campaign invariant fuzzer (3 seeds x FuzzActions)
    foreach ($si in 0..2) {
        $plan.Add(@{
            Name   = "fuzz_campaign_invariants[seed#$si]"
            Script = "res://tests/fuzz_campaign_invariants.gd"
            Args   = @("--seed-index=$si", "--actions=$FuzzActions")
        })
    }
    # Sharded 5-tier AI ladder (exact same 37 battles & assertions as standalone test_ai_tiers.gd)
    foreach ($shard in @("factions", "ladder_a", "ladder_b", "core", "ladder_c")) {
        $plan.Add(@{
            Name   = "test_ai_tiers[$shard]"
            Script = "res://tests/test_ai_tiers.gd"
            Args   = @("--suite=$shard")
        })
    }
}

$standardSuites = @(
    "res://tests/test_v060_factions.gd",
    "res://tests/test_v0101_living_continent.gd",
    "res://tests/test_campaign_intro_2d.gd",
    "res://tests/test_showcase.gd",
    "res://tests/test_v011_world_expansion.gd",
    "res://tests/test_kingdom_wars.gd",
    "res://tests/test_battle_withdraw.gd",
    "res://tests/test_mixed_squads.gd",
    "res://tests/test_siege_and_gen.gd",
    "res://tests/test_battle_templates.gd",
    "res://tests/test_village_battles.gd",
    "res://tests/test_campaign_village_raids.gd",
    "res://tests/test_v040_mechanics.gd",
    "res://tests/test_tutorial.gd",
    "res://tests/test_campaign_sim.gd",
    "res://tests/test_garrison.gd",
    "res://tests/test_campaign_siege.gd",
    "res://tests/test_conquest.gd",
    "res://tests/test_war_ai_sieges.gd",
    "res://tests/test_lord_relations.gd",
    "res://tests/test_campaign_armies.gd",
    "res://tests/test_campaign_crown.gd",
    "res://tests/test_round1_regressions.gd",
    "res://tests/test_round2_regressions.gd",
    "res://tests/test_round3_regressions.gd",
    "res://tests/test_round4_regressions.gd",
    "res://tests/test_campaign_scenes_smoke.gd",
    "res://tests/test_tutorial_battle_flow.gd",
    "res://tests/test_v0103_troop_trees.gd",
    "res://tests/run_balance_sim.gd",
    "res://tests/test_v010_skills_items.gd",
    "res://tests/test_encyclopedia.gd",
    "res://tests/test_campaign_hints.gd",
    "res://tests/test_player_colors.gd",
    "res://tests/test_v018_war_ecosystem.gd",
    "res://tests/test_multi_save_slots.gd",
    "res://tests/test_v0182_audit_regressions.gd",
    "res://tests/test_v0186_audit_regressions.gd",
    "res://tests/test_balance_progression.gd",
    "res://tests/test_battle_rewards.gd",
    "res://tests/test_playtest_bot_smoke.gd",
    "res://tests/test_ui_style_guard.gd",
    "res://tests/test_data_integrity.gd"
)

foreach ($sc in $standardSuites) {
    $plan.Add(@{
        Name   = [System.IO.Path]::GetFileNameWithoutExtension($sc)
        Script = $sc
        Args   = @()
    })
}

$maxConcurrent = [math]::Min($Jobs, $plan.Count)
$tempRunRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("calardia_test_userdata_{0}_{1}" -f (Get-Date -Format "yyyyMMdd_HHmmss"), $PID)
New-Item -ItemType Directory -Force -Path $tempRunRoot | Out-Null
$script:TaskSeq = 0

Write-Host ("=== Calardia Parallel Test Runner | mode={0} | tasks={1} | workers={2} ===" -f $Mode, $plan.Count, $maxConcurrent)
Write-Host ("    Isolated Godot user:// root: {0}" -f $tempRunRoot)

$wall = [System.Diagnostics.Stopwatch]::StartNew()
$running = [System.Collections.Generic.List[hashtable]]::new()
$results = [System.Collections.Generic.List[hashtable]]::new()
$nextIdx = 0

function Start-TestTask([hashtable]$item) {
    $script:TaskSeq++
    $taskUserDir = Join-Path $tempRunRoot ("task_{0:D3}" -f $script:TaskSeq)
    New-Item -ItemType Directory -Force -Path $taskUserDir | Out-Null

    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $GodotPath
    $argParts = [System.Collections.Generic.List[string]]::new()
    $argParts.Add("--headless")
    $argParts.Add("--path")
    $argParts.Add('"' + $ProjectRoot + '"')
    $argParts.Add("-s")
    $argParts.Add($item.Script)
    if ($item.Args.Count -gt 0) {
        $argParts.Add("--")
        foreach ($a in $item.Args) {
            $argParts.Add($a)
        }
    }
    $psi.Arguments = ($argParts -join " ")
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8

    # Isolate Godot user:// per test process so tests never touch the player's formal save directory
    # and concurrent test suites cannot race on shared user:// files.
    $psi.Environment["APPDATA"] = $taskUserDir
    $psi.Environment["LOCALAPPDATA"] = $taskUserDir
    $psi.Environment["USERPROFILE"] = $taskUserDir
    $psi.Environment["XDG_DATA_HOME"] = $taskUserDir
    $psi.Environment["XDG_CONFIG_HOME"] = $taskUserDir
    $psi.Environment["HOME"] = $taskUserDir

    $proc = [System.Diagnostics.Process]::new()
    $proc.StartInfo = $psi
    [void]$proc.Start()
    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $errTask = $proc.StandardError.ReadToEndAsync()
    return @{
        Item    = $item
        Process = $proc
        OutTask = $outTask
        ErrTask = $errTask
        UserDir = $taskUserDir
        Timer   = [System.Diagnostics.Stopwatch]::StartNew()
    }
}

try {
    while ($nextIdx -lt $plan.Count -or $running.Count -gt 0) {
        while ($nextIdx -lt $plan.Count -and $running.Count -lt $maxConcurrent) {
            $running.Add((Start-TestTask $plan[$nextIdx]))
            $nextIdx++
        }

        $finishedAny = $false
        for ($i = $running.Count - 1; $i -ge 0; $i--) {
            $r = $running[$i]
            if ($r.Process.HasExited) {
                $finishedAny = $true
                $r.Timer.Stop()
                $stdout = $r.OutTask.GetAwaiter().GetResult()
                $stderr = $r.ErrTask.GetAwaiter().GetResult()
                $exitCode = $r.Process.ExitCode
                $r.Process.Dispose()
                if (Test-Path $r.UserDir) {
                    Remove-Item -LiteralPath $r.UserDir -Recurse -Force -ErrorAction SilentlyContinue
                }

                $combined = ($stdout + "`n" + $stderr) -split "`r?`n"
                $summaryLine = ($combined | Where-Object { $_ -match "SUMMARY|Summary:|\[PASS\] All data|\[fuzz\] \d+ seeds|SCRIPT ERROR" } | Select-Object -Last 1)
                if (-not $summaryLine) {
                    $summaryLine = ($combined | Where-Object { $_.Trim() -ne "" } | Select-Object -Last 1)
                }
                $summaryLine = if ($summaryLine) { $summaryLine.Trim() } else { "" }

                $sec = [math]::Round($r.Timer.Elapsed.TotalSeconds, 2)
                $status = if ($exitCode -eq 0) { "PASS" } else { "FAIL" }
                $results.Add(@{
                    Name     = $r.Item.Name
                    Status   = $status
                    ExitCode = $exitCode
                    Seconds  = $sec
                    Summary  = $summaryLine
                    Output   = $combined
                })
                Write-Host ("[{0}] {1,-36} {2,6:N2}s  {3}" -f $status, $r.Item.Name, $sec, $summaryLine)
                $running.RemoveAt($i)
            }
        }
        if (-not $finishedAny) {
            Start-Sleep -Milliseconds 40
        }
    }
} finally {
    foreach ($r in $running) {
        try {
            if (-not $r.Process.HasExited) {
                $r.Process.Kill($true)
            }
            $r.Process.Dispose()
        } catch {}
    }
    if (Test-Path $tempRunRoot) {
        Remove-Item -LiteralPath $tempRunRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

$wall.Stop()
$failed = @($results | Where-Object { $_.ExitCode -ne 0 })
$cpuSum = ($results | Measure-Object -Property Seconds -Sum).Sum
$wallSec = [math]::Round($wall.Elapsed.TotalSeconds, 2)
$speedup = if ($wallSec -gt 0.01) { [math]::Round($cpuSum / $wallSec, 1) } else { 1.0 }

Write-Host ""
Write-Host ("=== SUMMARY: {0} / {1} PASSED ({2} FAILED) | wall={3:N2}s | cpu_sum={4:N2}s | parallelism={5}x ===" -f `
    ($results.Count - $failed.Count), $results.Count, $failed.Count, $wallSec, $cpuSum, $speedup)

if ($failed.Count -gt 0) {
    Write-Host ""
    Write-Host "=== FAILURE DETAILS ==="
    foreach ($f in $failed) {
        Write-Host ("--- {0} (exit={1}) ---" -f $f.Name, $f.ExitCode)
        $f.Output | Select-Object -Last 30 | ForEach-Object { Write-Host ("  " + $_) }
    }
    exit 1
}
exit 0
