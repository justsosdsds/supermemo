# run-kotlin-tests.ps1 -- Kotlin test entry point
#
# Why not `gradle test`:
#   Under a Chinese-named path (F:\Projects\<CJK>\kotlin), Gradle's test worker
#   reports ClassNotFoundException for every test class (worker path/encoding
#   issue, not a code problem). Setting -Dfile.encoding=UTF-8 does not help.
#   So we run the compiled classes through JUnitCore directly.
#
# Usage:  powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $root

# ---- build classpath -------------------------------------------------------
$cpParts = @("build\classes\kotlin\main", "build\classes\kotlin\test")

$cacheRoot = Join-Path $env:USERPROFILE ".gradle\caches\modules-2\files-2.1"
$jarPattern = '^(junit-4|hamcrest-core|kotlin-stdlib-2\.0\.0|kotlin-test-2\.0\.0|kotlin-test-junit-2\.0\.0)'
$jarFiles = Get-ChildItem $cacheRoot -Recurse -Filter '*.jar' -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match $jarPattern -and $_.Name -notmatch 'sources|javadoc' }
foreach ($j in $jarFiles) { $cpParts += $j.FullName }

$cp = $cpParts -join ';'

if ($jarFiles.Count -eq 0) {
    Write-Host "  [FATAL] junit jars not found under $cacheRoot" -ForegroundColor Red
    exit 2
}

# ---- test classes ----------------------------------------------------------
$tests = @(
    'com.supermemo.data.Real48Test',
    'com.supermemo.data.ExtestReadTest',
    'com.supermemo.data.RegistryComponTest',
    'com.supermemo.data.TwoPhaseCommitTest',
    'com.supermemo.data.CollectionStoreWriteTest',
    'com.supermemo.data.TxScope2Test',
    'com.supermemo.engine.SchedulerTest',
    'com.supermemo.engine.ExtractorTest',
    'com.supermemo.engine.ClozerTest',
    'com.supermemo.engine.CommandsEngineTest',
    'com.supermemo.engine.WorkloadPriorityTest',
    'com.supermemo.engine.StatsTest',
    'com.supermemo.engine.SessionTest',
    'com.supermemo.engine.KnowledgeTest',
    'com.supermemo.engine.ImportTest',
    'com.supermemo.reader.HtmlOffsetTest',
    'com.supermemo.reader.HtmlStyleTest',
    'com.supermemo.reader.HtmlTextStripTest',
    'com.supermemo.reader.OffsetBridgeTest',
    'com.supermemo.reader.PlainTextToHtmlTest',
    'com.supermemo.engine.PriorityQueueTest',
    'com.supermemo.engine.SettingsRegistryTest',
    'com.supermemo.engine.WebPlanTest',
    'com.supermemo.engine.EditorTest',
    'com.supermemo.engine.ToolsTest',
    'com.supermemo.engine.SearchTest',
    'com.supermemo.reader.NReaderBlocksTest',
    'com.supermemo.reader.NReaderEditTest',
    'com.supermemo.reader.NReaderReadPointTest',
    'com.supermemo.reader.NReaderImageTest',
    'com.supermemo.engine.ConceptStatsTest',
    'com.supermemo.engine.ExtrasTest',
    'com.supermemo.engine.FsrsTest',
    'com.supermemo.engine.FsrsFitTest',
    'com.supermemo.engine.TreeOpsTest',
    'com.supermemo.source.HtmlImportTest',
    'com.supermemo.source.EpubTest'
    'com.supermemo.source.SourceKindDetectTest'
    'com.supermemo.safety.MasterReadOnlyTest',
    'com.supermemo.safety.DocumentImmutabilityTest',
    'com.supermemo.safety.PersistenceTest',
    'com.supermemo.safety.SourceIntegrityTest',
    'com.supermemo.safety.BackupRestoreTest',
    'com.supermemo.safety.CrashRecoveryTest',
    'com.supermemo.safety.EncodingTest',
    'com.supermemo.safety.StressTest',
    'com.supermemo.safety.PathRobustnessTest',
    'com.supermemo.corpus.CorpusFidelityTest',
    'com.supermemo.corpus.HtmlCorpusFidelityTest',
    'com.supermemo.corpus.ImporterGapRegressionTest',
    'com.supermemo.reader.AnnotationStoreTest',
    'com.supermemo.engine.RichExtractTest',
    'com.supermemo.engine.PurgeElementTest'
)

# ---- run ------------------------------------------------------------------
$pass = 0
$fail = 0
$bad = @()

foreach ($t in $tests) {
    $short = $t -replace 'com\.supermemo\.', ''
    $out = & java -cp $cp org.junit.runner.JUnitCore $t 2>&1

    $okMatch = $out | Select-String -Pattern '^OK \((\d+) tests?\)'
    if ($okMatch) {
        $n = [int]$okMatch.Matches[0].Groups[1].Value
        $pass += $n
        Write-Host ("  PASS  {0,-48} {1,3}" -f $short, $n) -ForegroundColor Green
        continue
    }

    $failMatch = $out | Select-String -Pattern '^Tests run: (\d+),\s+Failures: (\d+)'
    if ($failMatch) {
        $n = [int]$failMatch.Matches[0].Groups[1].Value
        $f = [int]$failMatch.Matches[0].Groups[2].Value
        $pass += ($n - $f)
        $fail += $f
        Write-Host ("  FAIL  {0,-48} {1,3} pass / {2} fail" -f $short, ($n - $f), $f) -ForegroundColor Red
        $out | Select-String -Pattern '^\d+\) ' | Select-Object -First 5 | ForEach-Object {
            Write-Host ("          " + $_.Line.Trim()) -ForegroundColor DarkYellow
        }
        $bad += $t
    } else {
        Write-Host ("  ERROR {0,-48} class not found or crashed" -f $short) -ForegroundColor Red
        $out | Select-Object -Last 3 | ForEach-Object {
            Write-Host ("          " + $_) -ForegroundColor DarkYellow
        }
        $bad += $t
    }
}

Write-Host ""
Write-Host ("  ===== TOTAL: {0} passed / {1} failed =====" -f $pass, $fail)
if ($bad.Count -gt 0) {
    Write-Host ("  failing classes: " + ($bad -join ', ')) -ForegroundColor Red
    exit 1
}
exit 0
