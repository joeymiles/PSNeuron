# Checks the coach against real training runs. It sets networks up badly on purpose, asks for
# advice, follows it, and compares the result with ignoring it for the same number of epochs.
#   pwsh -File tests/Test-Advice.ps1
param([int]$Seeds = 6, [switch]$Detail)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
Import-Module (Join-Path $root 'src' 'PSNeuron' 'PSNeuron.psd1') -Force
$failed = 0

$readings = [float[][]]@(New-PSNeuronServerReading -Count 500 -Random ([Random]::new(1)))
$digits = Import-PSNeuronDigit
$data = @{
    XOR    = New-PSNeuronDataset -Rows (Get-PSNeuronXorData) -InputCount 2
    Circle = New-PSNeuronDataset -Rows (Get-PSNeuronDotData) -InputCount 2
    Spiral = New-PSNeuronDataset -Rows (Get-PSNeuronDotData -Pattern Spiral) -InputCount 2
    Sine   = New-PSNeuronDataset -Rows @(for ($i = 0; $i -lt 60; $i++) { , [float[]]@(0..4 | ForEach-Object { 0.5 + 0.5 * [math]::Sin(($i + $_) * 0.25) }) }) -InputCount 4
    Health = [PSNeuron.Dataset]::new($readings, $readings)
    Digits = $digits.Train.Slice(0, 500)
    Few    = $digits.Train.Slice(0, 60)
}

function New-Case([string]$Data, [string]$Activation, [double]$Rate, [int[]]$Hidden, [int]$Epochs, [string[]]$Expect, [hashtable]$Options) {
    [pscustomobject]@{ Data = $Data; Activation = $Activation; Rate = $Rate; Hidden = $Hidden; Epochs = $Epochs; Expect = $Expect; Options = $Options }
}
function New-Net($Case, [int]$Seed, $Change = @{}) {
    $d = $data[$Case.Data]
    $output = switch ($Case.Data) { 'Sine' { 'Linear' } { $_ -in 'Digits', 'Few' } { 'Softmax' } default { 'Sigmoid' } }
    $p = @{ Inputs = $d.InputCount; Outputs = $d.OutputCount; OutputActivation = $output; Seed = $Seed
        Activation = $Change.Activation ?? $Case.Activation; LearningRate = $Change.LearningRate ?? $Case.Rate }
    $h = $Change.Hidden ?? $Case.Hidden
    if ($h.Count) { $p.Hidden = $h }
    $net = New-PSNeuronNetwork @p
    $o = $net.GetOptions()
    foreach ($set in $Case.Options, $Change.Options) { if ($set) { foreach ($k in $set.Keys) { $o.$k = $set[$k] } } }
    $net.UseOptions($o)
    if ($o.Start -ne 'Xavier') { $net.Reset($Seed) }
    $net
}

# What a run should be told, and how often following it has to help.
$cases = @(
    New-Case XOR    Sigmoid 0.5   @()       400  NoHidden
    New-Case Circle tanh    0.1   @()       200  NoHidden
    New-Case Circle tanh    5     @(8, 8)   200  TooFast, Stuck
    New-Case Circle Sigmoid 5     @(8, 8)   200  TooFast, Stuck
    New-Case Circle ReLU    2     @(8, 8)   200  AllSilent, TooFast, SomeSilent, Bouncing
    New-Case Circle tanh    0.002 @(8, 8)   300  Slow
    New-Case Circle Sigmoid 0.1   @(8, 8)   200  Slow
    New-Case Circle tanh    0.1   @(1)      600  TooSmall, Slow
    New-Case Spiral tanh    2     @(10, 10) 400  TooFast, Stuck
    New-Case Spiral tanh    0.02  @(10, 10) 400  Slow
    New-Case Sine   tanh    5     @(6)      50   BlewUp
    New-Case Health ReLU    0.02  @(8, 2, 8) 60  SomeSilent, Slow
    New-Case Health tanh    0.1   @(1)      60   TooSmall
    New-Case Digits tanh    5     @(24)     15   Stuck, TooFast
    New-Case Digits ReLU    0.5   @(24)     15   AllSilent, Stuck
    New-Case Digits tanh    0.02  @(2)      80   TooSmall, Slow, Improving
    New-Case XOR    ReLU    0.5   @(4)      400  SomeSilent, Good, Polishing, AllSilent
    New-Case Circle tanh    0.1   @(8, 8)   200  Copies @{ Start = 'Zero' }
    New-Case Digits tanh    0.02  @(24)     30   Copies @{ Start = 'Zero' }
    New-Case Spiral tanh    0.1   @(10, 10) 300  SlowedDown @{ Schedule = 'Cosine'; ScheduleEpochs = 250 }
    New-Case Circle tanh    0.1   @(8, 8)   300  HeldBack @{ WeightDecay = 0.1 }
    New-Case Circle tanh    1     @(8, 8)   200  TooFast, Bouncing, Stuck @{ Method = 'Adam' }
    New-Case Circle GELU    0.002 @(8, 8)   300  Slow
)
foreach ($case in $cases) {
    $d = $data[$case.Data]
    $helped = 0; $asked = 0; $states = @(); $before = @(); $ignored = @(); $followed = @()
    foreach ($seed in 1..$Seeds) {
        $net = New-Net $case $seed
        $null = $net.TrainFor($d, $case.Epochs, [double]::MaxValue)
        $advice = Get-PSNeuronAdvice $net $d
        $states += $advice.State
        if (-not $advice.Try.Count) { continue }
        $asked++
        $try = $advice.Try[0]
        $now = [PSNeuron.Checkup]::new($net, $d, 1000).Learned
        # Follow the first suggestion for as long again, starting over where it says so.
        if ($try.Fresh) { $new = New-Net $case ($seed + 100) $try }
        else { $new = New-Net $case $seed $try; $new.RestoreWeights($net.CloneWeights()) }
        $null = $new.TrainFor($d, 2 * $case.Epochs, [double]::MaxValue)
        $null = $net.TrainFor($d, 2 * $case.Epochs, [double]::MaxValue)
        $a = [PSNeuron.Checkup]::new($net, $d, 1000).Learned
        $b = [PSNeuron.Checkup]::new($new, $d, 1000).Learned
        if ([double]::IsNaN($a)) { $a = -9 }
        $before += $now; $ignored += $a; $followed += $b
        if ($b -gt $a + 0.01 -or $b -gt 0.95) { $helped++ }
    }
    $odd = @($states | Where-Object { $_ -notin $case.Expect })
    $ok = $odd.Count -le [math]::Floor($Seeds / 6) -and $helped -ge [math]::Ceiling($asked * 0.65)
    if (-not $ok) { $failed++ }
    '{0} {1,-6} {2,-7} rate {3,-5} [{4,-5}] helped {5} of {6}   {7}' -f ($ok ? '  ok   ' : '  FAIL '), $case.Data, $case.Activation, $case.Rate, ($case.Hidden -join ','), $helped, $asked, (($states | Group-Object | ForEach-Object { "$($_.Name) x$($_.Count)" }) -join ', ')
    if ($Detail) { "          ignored $(($ignored | ForEach-Object { '{0:N2}' -f $_ }) -join ' ')   followed $(($followed | ForEach-Object { '{0:N2}' -f $_ }) -join ' ')" }
}

# Healthy runs must not be told that something is wrong.
$healthy = @(
    @((New-Case XOR Sigmoid 0.5 @(4) 4000), 4000), @((New-Case Circle tanh 0.1 @(8, 8) 1000), 1000), @((New-Case Spiral tanh 0.1 @(10, 10) 3000), 3000)
    @((New-Case Sine tanh 0.05 @(6) 500), 500), @((New-Case Health tanh 0.1 @(8, 2, 8) 200), 200), @((New-Case Digits tanh 0.02 @(24) 60), 60)
    @((New-Case Circle tanh 0.005 @(8, 8) 400 $null @{ Method = 'Adam' }), 400), @((New-Case Circle GELU 0.1 @(8, 8) 1000), 1000)
)
foreach ($pair in $healthy) {
    $case = $pair[0]
    $states = foreach ($seed in 1..$Seeds) {
        $net = New-Net $case $seed
        $null = $net.TrainFor($data[$case.Data], $pair[1], [double]::MaxValue)
        (Get-PSNeuronAdvice $net $data[$case.Data]).Mood
    }
    $good = @($states | Where-Object { $_ -eq 'Good' }).Count
    $ok = $good -ge $Seeds - 1
    if (-not $ok) { $failed++ }
    '{0} {1,-6} as the lesson sets it up: told it went well {2} of {3}' -f ($ok ? '  ok   ' : '  FAIL '), $case.Data, $good, $Seeds
}

# Too few examples has to be recognized as memorizing, and all of them must not.
foreach ($set in @(@('Few', $data.Few, 200, 'Memorizing'), @('Digits', $digits.Train, 40, 'Good'))) {
    $net = New-Net (New-Case $set[0] tanh 0.02 @(24) 1) 1
    $null = $net.TrainFor($set[1], $set[2], [double]::MaxValue)
    $advice = Get-PSNeuronAdvice $net $set[1] -TestData $digits.Test
    $ok = $advice.State -eq $set[3]
    if (-not $ok) { $failed++ }
    '{0} {1} examples of digits: {2}. {3}' -f ($ok ? '  ok   ' : '  FAIL '), $set[1].Count, $advice.State, $advice.Text
}
# One epoch gives one loss, so there is nothing to compare it with yet.
foreach ($epochs in 1, 2) {
    $net = New-Net (New-Case XOR Sigmoid 0.5 @(1) 1) 1
    $null = $net.TrainFor($data.XOR, $epochs, [double]::MaxValue)
    $advice = Get-PSNeuronAdvice $net $data.XOR
    $ok = $advice.State -eq 'Early' -and $advice.Text -notlike '*1 epochs*' -and ($advice.Text -like 'Loss went from*') -eq ($epochs -gt 1)
    if (-not $ok) { $failed++ }
    '{0} after {1}: {2}' -f ($ok ? '  ok   ' : '  FAIL '), $epochs, $advice.Text
}
if ($failed) { "`n$failed failed"; exit 1 }
"`nThe advice holds up"
