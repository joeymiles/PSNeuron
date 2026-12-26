# Checks the engines, the commands and the lessons' data. Runs on Windows, Linux and macOS:
#   pwsh -File tests/Test-PSNeuron.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
Import-Module (Join-Path $root 'src' 'PSNeuron' 'PSNeuron.psd1') -Force
$script:failed = 0

function Test([string]$Name, [scriptblock]$Body) {
    try { & $Body; Write-Host "  ok    $Name" }
    catch { $script:failed++; Write-Host "  FAIL  $Name`n        $_" -ForegroundColor Red }
}
function Assert($Condition, [string]$Message) { if (-not $Condition) { throw $Message } }
function AssertThrows([scriptblock]$Body, [string]$Like) {
    $message = $null
    try { $null = & $Body } catch { $message = "$_" }
    Assert $message 'Expected an error, got none.'
    Assert ($message -like $Like) "Unexpected error: $message"
}
function LargestWeightGap($A, $B) {
    $gap = 0.0
    $wa = $A.CloneWeights(); $wb = $B.CloneWeights()
    for ($l = 0; $l -lt $wa.Count; $l++) {
        for ($i = 0; $i -lt $wa[$l].Count; $i++) { $gap = [math]::Max($gap, [double][math]::Abs($wa[$l][$i] - $wb[$l][$i])) }
    }
    $gap
}
$xor = New-PSNeuronDataset -Rows (Get-PSNeuronXorData) -InputCount 2

Write-Host 'Engines'
foreach ($case in @(
        @{ Hidden = @(3); Act = 'Sigmoid'; Out = 'Sigmoid'; Outputs = 1 }
        @{ Hidden = @(9, 5); Act = 'tanh'; Out = 'Linear'; Outputs = 2 }
        @{ Hidden = @(12); Act = 'ReLU'; Out = 'Softmax'; Outputs = 3 }
        @{ Hidden = @(8, 4); Act = 'Leaky ReLU'; Out = 'Sigmoid'; Outputs = 1 }
        @{ Hidden = @(8, 4); Act = 'GELU'; Out = 'Softmax'; Outputs = 3 }
        @{ Hidden = @(); Act = 'Sigmoid'; Out = 'Sigmoid'; Outputs = 1 }
    )) {
    $name = "$($case.Hidden -join ',') $($case.Act)/$($case.Out)"
    Test "the C# and PowerShell engines agree ($name)" {
        $param = @{ Inputs = 11; Outputs = $case.Outputs; Activation = $case.Act; OutputActivation = $case.Out; LearningRate = 0.2; Seed = 3 }
        if ($case.Hidden) { $param.Hidden = $case.Hidden }
        $fast = New-PSNeuronNetwork @param
        $classic = ConvertTo-PSNeuronClassic $fast
        $before = $fast.CloneWeights()
        $random = [Random]::new(5)
        for ($s = 0; $s -lt 25; $s++) {
            $x = [float[]]@(1..11 | ForEach-Object { $random.NextDouble() })
            $t = [float[]]::new($case.Outputs); $t[$random.Next($case.Outputs)] = 1
            $fast.TrainSample($x, $t); $classic.TrainSample($x, $t)
        }
        $back = New-PSNeuronNetwork @param
        Copy-PSNeuronClassicWeight -From $classic -To $back
        $gap = LargestWeightGap $fast $back
        Assert ($gap -lt 1e-5) "Weights differ by $gap"
        $moved = $fast.CloneWeights()
        Assert ($moved[0][0] -ne $before[0][0]) 'Training changed nothing.'
        $a = $fast.Predict($x); $b = $classic.GetOutput($x)
        for ($i = 0; $i -lt $a.Count; $i++) { Assert ([math]::Abs($a[$i] - $b[$i]) -lt 1e-5) 'Answers differ.' }
    }
    Test "the learning step follows the slope of the loss ($name)" {
        $param = @{ Inputs = 4; Outputs = $case.Outputs; Activation = $case.Act; OutputActivation = $case.Out; LearningRate = 1; Seed = 8 }
        if ($case.Hidden) { $param.Hidden = $case.Hidden }
        $net = New-PSNeuronNetwork @param
        $target = [float[]]::new($case.Outputs); $target[0] = 1
        $row = [PSNeuron.Dataset]::new([float[][]](, [float[]](0.2, 0.9, 0.4, 0.7)), [float[][]](, $target))
        $start = $net.CloneWeights()
        $net.TrainSample($row.Inputs[0], $row.Targets[0])
        $after = $net.CloneWeights()
        $net.RestoreWeights($start)
        # The step uses half the squared error, so the reported mean is scaled to match.
        $scale = if ($case.Out -eq 'Softmax') { 1.0 } else { $case.Outputs / 2.0 }
        $sizes = $net.GetSizes()
        for ($l = 0; $l -lt $net.LayerCount; $l++) {
            for ($n = 0; $n -lt $sizes[$l + 1]; $n++) {
                for ($i = 0; $i -le $sizes[$l]; $i++) {
                    $w = $net.GetWeight($l, $n, $i); $e = 0.01
                    $net.SetWeight($l, $n, $i, $w + $e); $up = $net.Loss($row)
                    $net.SetWeight($l, $n, $i, $w - $e); $down = $net.Loss($row)
                    $net.SetWeight($l, $n, $i, $w)
                    $slope = ($up - $down) / (2 * $e) * $scale
                    $step = $w - $after[$l][$n * ($sizes[$l] + 1) + $i]
                    Assert ([math]::Abs($slope - $step) -lt 0.002) "Layer $l neuron $n weight ${i}: slope $slope, step $step"
                }
            }
        }
    }
}
Test 'XOR is solved from 20 different starts' {
    foreach ($seed in 1..20) {
        $net = New-PSNeuronNetwork -Inputs 2 -Hidden 4 -Outputs 1 -LearningRate 0.5 -Seed $seed
        $null = Invoke-PSNeuronTraining $net $xor -Epochs 20000
        Assert ($net.Accuracy($xor) -eq 1) "Seed $seed did not solve it (loss $($net.Loss($xor)))"
    }
}
Test 'a single neuron learns AND' {
    $and = New-PSNeuronDataset -Rows @((0, 0, 0), (0, 1, 0), (1, 0, 0), (1, 1, 1)) -InputCount 2
    $net = New-PSNeuronNetwork -Inputs 2 -Outputs 1 -LearningRate 0.5 -Seed 1
    $null = Invoke-PSNeuronTraining $net $and -Epochs 2000
    Assert ($net.Accuracy($and) -eq 1) 'AND was not learned.'
}
Test 'the same seed gives the same result' {
    $a, $b = 1..2 | ForEach-Object {
        $n = New-PSNeuronNetwork -Inputs 2 -Hidden 3 -Outputs 1 -Seed 42
        $null = Invoke-PSNeuronTraining $n $xor -Epochs 50; $n
    }
    Assert ((LargestWeightGap $a $b) -eq 0) 'Two runs with one seed differ.'
}
Test 'training in slices matches training in one go' {
    $a = New-PSNeuronNetwork -Inputs 2 -Hidden 3 -Outputs 1 -Seed 4
    $b = New-PSNeuronNetwork -Inputs 2 -Hidden 3 -Outputs 1 -Seed 4
    $null = $a.TrainFor($xor, 300, [double]::MaxValue)
    while ($b.Epoch -lt 300) { $null = $b.TrainFor($xor, 300 - $b.Epoch, 0.01) }
    Assert ((LargestWeightGap $a $b) -eq 0) 'Slicing changed the result.'
    Assert ($b.LossHistory.Count -eq 300) 'Loss history is incomplete.'
}
Test 'adding neurons keeps the answers the same' {
    $old = New-PSNeuronNetwork -Inputs 2 -Hidden 3, 2 -Outputs 1 -Seed 6
    foreach ($bigger in @((4, 2), (3, 3))) {
        $new = New-PSNeuronNetwork -Inputs 2 -Hidden $bigger -Outputs 1 -Seed 7
        $new.CopyOverlap($old)
        foreach ($x in $xor.Inputs) { Assert ([math]::Abs($old.Predict($x)[0] - $new.Predict($x)[0]) -lt 1e-6) "Answers changed for $bigger" }
    }
}
Test 'the PowerShell engine keeps its best weights' {
    foreach ($seed in 1..5) {
        $classic = ConvertTo-PSNeuronClassic (New-PSNeuronNetwork -Inputs 2 -Hidden 3 -Outputs 1 -LearningRate 3 -Seed $seed)
        $rows = [float[][]]@(Get-PSNeuronXorData)
        $classic.TrainNetwork($rows, 15, $rows, 1000)
        $best = ($classic.GetLossHistoryArray() | Measure-Object -Minimum).Minimum
        Assert ($classic.CalculateLoss($rows) -le $best * 1.0001) 'Ended on worse weights.'
    }
}

Write-Host 'Training options'
# What one step should do, worked out again here in the plainest way: the average correction of all
# rows, shortened if it is too long, then turned into a step by the chosen method.
$reference = {
    param($Net, $Data, [int]$Steps)
    $o = $Net.GetOptions(); $rate = [double]$Net.LearningRate; $sizes = $Net.GetSizes()
    $probe = New-PSNeuronNetwork -Inputs $sizes[0] -Hidden $sizes[1] -Outputs $sizes[2] -Activation $Net.Activation -OutputActivation $Net.OutputActivation -LearningRate 1 -Seed 1
    $w = @($Net.CloneWeights() | ForEach-Object { , [double[]]$_ })
    $m = @($w | ForEach-Object { , [double[]]::new($_.Count) }); $v = @($w | ForEach-Object { , [double[]]::new($_.Count) })
    foreach ($t in 1..$Steps) {
        $g = @($w | ForEach-Object { , [double[]]::new($_.Count) })
        for ($r = 0; $r -lt $Data.Count; $r++) {
            $probe.RestoreWeights([float[][]]@($w | ForEach-Object { , [float[]]$_ }))
            $probe.TrainSample($Data.Inputs[$r], $Data.Targets[$r])
            $after = $probe.CloneWeights()
            for ($l = 0; $l -lt 2; $l++) { for ($i = 0; $i -lt $w[$l].Count; $i++) { $g[$l][$i] += ([float]$w[$l][$i] - $after[$l][$i]) / $Data.Count } }
        }
        $sum = 0.0
        foreach ($layer in $g) { foreach ($x in $layer) { $sum += $x * $x } }
        $by = if ($o.ClipAt -gt 0 -and [math]::Sqrt($sum) -gt $o.ClipAt) { $o.ClipAt / [math]::Sqrt($sum) } else { 1.0 }
        for ($l = 0; $l -lt 2; $l++) {
            for ($i = 0; $i -lt $w[$l].Count; $i++) {
                $x = $g[$l][$i] * $by
                $isBias = $i % ($sizes[$l] + 1) -eq $sizes[$l]
                if (-not $isBias) { $w[$l][$i] *= 1 - $rate * $o.WeightDecay }
                $w[$l][$i] -= switch ($o.Method) {
                    'Plain' { $rate * $x }
                    'Momentum' { $m[$l][$i] = 0.9 * $m[$l][$i] + $x; $rate * $m[$l][$i] }
                    'Adam' {
                        $m[$l][$i] = 0.9 * $m[$l][$i] + 0.1 * $x; $v[$l][$i] = 0.999 * $v[$l][$i] + 0.001 * $x * $x
                        $rate * ($m[$l][$i] / (1 - [math]::Pow(0.9, $t))) / ([math]::Sqrt($v[$l][$i] / (1 - [math]::Pow(0.999, $t))) + 1e-8)
                    }
                }
            }
        }
    }
    , $w
}
foreach ($case in @(
        @{ Method = 'Plain'; LearningRate = 0.5 }
        @{ Method = 'Plain'; LearningRate = 0.5; ClipAt = 0.05; WeightDecay = 0.1 }
        @{ Method = 'Momentum'; LearningRate = 0.2 }
        @{ Method = 'Momentum'; LearningRate = 0.2; WeightDecay = 0.1 }
        @{ Method = 'Adam'; LearningRate = 0.02 }
        @{ Method = 'Adam'; LearningRate = 0.02; ClipAt = 0.05; WeightDecay = 0.1 }
    )) {
    Test "$(($case.Keys | Sort-Object -Descending | ForEach-Object { "$_ $($case[$_])" }) -join ', ') takes the right steps" {
        $net = New-PSNeuronNetwork -Inputs 2 -Hidden 5 -Outputs 1 -Activation tanh -BatchSize 0 -Seed 3 @case
        $want = & $reference $net $xor 6
        $null = $net.TrainFor($xor, 6, [double]::MaxValue)
        $have = $net.CloneWeights(); $gap = 0.0
        for ($l = 0; $l -lt 2; $l++) { for ($i = 0; $i -lt $have[$l].Count; $i++) { $gap = [math]::Max($gap, [math]::Abs($have[$l][$i] - $want[$l][$i])) } }
        # The correction is measured from rounded weights, and Adam makes tiny ones as large as the rest.
        Assert ($gap -lt 2e-4) "Weights are off by $gap"
    }
}
Test 'groups of one with an option that does nothing match the plain step' {
    $a = New-PSNeuronNetwork -Inputs 2 -Hidden 4 -Outputs 1 -LearningRate 0.5 -Seed 2
    $b = New-PSNeuronNetwork -Inputs 2 -Hidden 4 -Outputs 1 -LearningRate 0.5 -Seed 2 -ClipAt 1000
    $null = $a.TrainFor($xor, 200, [double]::MaxValue); $null = $b.TrainFor($xor, 200, [double]::MaxValue)
    Assert ((LargestWeightGap $a $b) -lt 1e-4) 'They went different ways.'
}
Test 'schedules rise and fall as they say' {
    $o = [PSNeuron.TrainingOptions]@{ Schedule = 'Cosine' }
    foreach ($pair in @((0, 1), (0.5, 0.505), (1, 0.01), (3, 0.01))) { Assert ([math]::Abs($o.RateFactor($pair[0]) - $pair[1]) -lt 1e-9) "Cosine at $($pair[0]): $($o.RateFactor($pair[0]))" }
    $o.Schedule = 'Warmup'
    foreach ($pair in @((0, 0.01), (0.05, 0.5), (0.1, 1), (1, 0.01))) { Assert ([math]::Abs($o.RateFactor($pair[0]) - $pair[1]) -lt 1e-9) "Warm-up at $($pair[0]): $($o.RateFactor($pair[0]))" }
    $net = New-PSNeuronNetwork -Inputs 2 -Hidden 3 -Outputs 1 -LearningRate 0.5 -Seed 1 -Schedule Cosine -ScheduleEpochs 10
    $null = $net.TrainFor($xor, 10, [double]::MaxValue)
    Assert ([math]::Abs($net.CurrentRate - 0.005) -lt 1e-6) "The rate ended at $($net.CurrentRate)"
}
Test 'dropout only takes part in training' {
    $net = New-PSNeuronNetwork -Inputs 2 -Hidden 40 -Outputs 1 -Activation tanh -LearningRate 0.05 -Seed 1 -Dropout 0.5
    $null = $net.TrainFor($xor, 300, [double]::MaxValue)
    $a = $net.Predict($xor.Inputs[1])[0]; $b = $net.Predict($xor.Inputs[1])[0]
    Assert ($a -eq $b) 'The same question got two answers.'
    Assert ($net.Loss($xor) -lt 0.25) 'It learned nothing.'
}
Test 'starting weights follow the chosen range' {
    foreach ($start in 'Xavier', 'He', 'Zero') {
        $net = New-PSNeuronNetwork -Inputs 100 -Hidden 200 -Outputs 1 -Activation ReLU -Seed 1 -Start $start
        $w = [float[]]$net.CloneWeights()[0]
        $largest = ($w | ForEach-Object { [math]::Abs($_) } | Measure-Object -Maximum).Maximum
        $limit = switch ($start) { 'Xavier' { [math]::Sqrt(6 / 300) } 'He' { [math]::Sqrt(6 / 100) } 'Zero' { 0 } }
        Assert ($largest -le $limit + 1e-6 -and $largest -ge 0.98 * $limit) "$start reaches $largest instead of $limit"
    }
}
Test 'early stopping brings back the best weights' {
    $lesson = New-PSNeuronTextLesson (Get-Content (Join-Path $root 'data' 'next-word.txt'))
    $net = New-PSNeuronNetwork -Inputs $lesson.Data.InputCount -Hidden 16 -Outputs $lesson.Names.Count -Activation tanh -OutputActivation Softmax -LearningRate 0.05 -Seed 1
    $net.Watch = [PSNeuron.EarlyStop]::new($lesson.Test, 10)
    $null = $net.TrainFor($lesson.Data, 300, [double]::MaxValue)
    $w = $net.Watch
    Assert ($w.Stopped -and $net.Epoch -eq $w.BestEpoch + 10) "Stopped at $($net.Epoch), best at $($w.BestEpoch)"
    Assert ([math]::Abs($net.Loss($lesson.Test) - $w.Best) -lt 1e-9) 'These are not the best weights.'
}
Test 'a network keeps its options when it is saved' {
    $file = Join-Path ([IO.Path]::GetTempPath()) "psneuron-$([guid]::NewGuid()).json"
    try {
        $net = New-PSNeuronNetwork -Inputs 2 -Hidden 3 -Outputs 1 -Activation GELU -Method Adam -LearningRate 0.01 -BatchSize 8 -Schedule Warmup -ScheduleEpochs 50 -WeightDecay 0.01 -Dropout 0.1 -ClipAt 1 -Start He
        Export-PSNeuronNetwork $net $file
        Assert ((Import-PSNeuronNetwork $file).GetOptions().Key -eq $net.GetOptions().Key) 'The options changed.'
        Export-PSNeuronNetwork (New-PSNeuronNetwork -Inputs 2 -Outputs 1) $file
        Assert (-not (Get-Content $file -Raw | ConvertFrom-Json).training) 'An ordinary network was saved with options.'
        Assert ((Import-PSNeuronNetwork $file).GetOptions().IsPlain) 'An ordinary network came back with options.'
    }
    finally { Remove-Item $file -ErrorAction Ignore }
}
Test 'the PowerShell engine refuses options it does not have' {
    AssertThrows { Invoke-PSNeuronTraining (New-PSNeuronNetwork -Inputs 2 -Hidden 3 -Outputs 1 -Method Adam) $xor -Engine PowerShell } '*only takes plain steps*'
}

Write-Host 'Scores and other methods'
Test 'precision, recall and F1 match a count by hand' {
    # 100 rows, 5 of them class 1. It says class 1 four times and is right three times.
    $answers = [int[]](@(1) * 5 + @(0) * 95)
    $said = [int[]](@(1) * 3 + @(0) * 2 + @(1) + @(0) * 94)
    $card = [PSNeuron.ScoreCard]::new($answers, $said, 2)
    Assert ($card.Precision(1) -eq 0.75 -and $card.Recall(1) -eq 0.6) "$($card.Precision(1)) and $($card.Recall(1))"
    Assert ([math]::Abs($card.F1(1) - 2 * 0.75 * 0.6 / 1.35) -lt 1e-12) "F1 is $($card.F1(1))"
    Assert ($card.Accuracy -eq 0.97 -and $card.AlwaysTheSame -eq 0.95) "Accuracy $($card.Accuracy)"
    Assert (($card.WorstMixUp() -join ',') -eq '1,0,2') "Worst mix-up $($card.WorstMixUp())"
    $never = @(Get-PSNeuronScore -Card ([PSNeuron.ScoreCard]::new($answers, [int[]]::new(100), 2)) -Names Healthy, Fault)
    Assert ($never[1].Answer -eq 'Fault' -and $null -eq $never[1].Precision -and $never[1].Recall -eq 0) 'An answer that was never given should have no precision.'
}
Test 'moving the limit trades precision for recall' {
    $data = New-PSNeuronDataset -Rows (Get-PSNeuronDotData -Pattern Moons) -InputCount 2
    $net = New-PSNeuronNetwork -Inputs 2 -Outputs 1 -LearningRate 0.1 -Seed 1
    $null = $net.TrainFor($data, 200, [double]::MaxValue)
    $low, $high = foreach ($limit in 0.1, 0.9) { (Get-PSNeuronScore $net $data -Limit $limit)[1] }
    Assert ($low.Recall -gt $high.Recall -and $low.Precision -lt $high.Precision) "$low $high"
}
Test 'the other methods learn what they should, and no more' {
    $circle = New-PSNeuronDataset -Rows (Get-PSNeuronDotData) -InputCount 2
    $r = @{}; Compare-PSNeuronMethod $circle | ForEach-Object { $r[$_.Method] = $_.Practice }
    # One straight border can't go around a circle. The other three can.
    Assert ($r['Logistic regression'] -lt 0.75) "Logistic regression got $($r['Logistic regression'])"
    foreach ($m in 'Naive Bayes', 'Decision tree', 'Nearest neighbors') { Assert ($r[$m] -gt 0.95) "$m got $($r[$m])" }
    $digits = Import-PSNeuronDigit
    foreach ($m in Compare-PSNeuronMethod $digits.Train -TestData $digits.Test) { Assert ($m.Unseen -gt 0.7) "$($m.Method) reads $($m.Unseen)" }
}
Test 'a tree can show its questions and neighbors can be looked up' {
    $and = New-PSNeuronDataset -Rows @((0, 0, 0), (0, 1, 0), (1, 0, 0), (1, 1, 1)) -InputCount 2
    $tree = [PSNeuron.DecisionTree]::new(); $tree.Learn($and)
    $limits = [Collections.Generic.List[float]]::new()
    $path = $tree.Path([float[]](1, 1), $limits)
    Assert ($path.Count -eq 2 -and $limits[0] -eq 0.5 -and $tree.Answer([float[]](1, 1)) -eq 1) "It asked $($path.Count) questions."
    $near = [PSNeuron.NearestNeighbors]::new(); $near.Learn($and)
    Assert ($near.Closest([float[]](0.9, 0.2))[0] -eq 2) 'The closest example is not the closest.'
}
Test 'faults in the test set are marked as faults' {
    $t = New-PSNeuronFaultTest
    Assert ($t.Readings.Count -eq 1000 -and ($t.IsFault | Measure-Object -Sum).Sum -eq 50) 'Unexpected counts.'
}

Write-Host 'Commands'
Test 'both engines can be chosen for training' {
    $net = New-PSNeuronNetwork -Inputs 2 -Hidden 3 -Outputs 1 -LearningRate 0.5 -Seed 2
    $start = $net.Loss($xor)
    $report = Invoke-PSNeuronTraining $net $xor -Epochs 60 -Engine PowerShell
    Assert ($report.Epochs -eq 60 -and $net.Epoch -eq 60) 'Epochs were not counted.'
    Assert ($report.Loss -lt $start) 'Loss did not fall.'
}
Test 'validation data keeps the best weights and can stop early' {
    $net = New-PSNeuronNetwork -Inputs 2 -Hidden 4 -Outputs 1 -LearningRate 4 -Seed 2
    $r = Invoke-PSNeuronTraining $net $xor -Epochs 5000 -ValidationData $xor -Patience 40
    $best = ($net.LossHistory | Measure-Object -Minimum).Minimum
    Assert ([math]::Abs($r.ValidationLoss - $best) -lt 1e-9) 'Not the best weights.'
    AssertThrows { Invoke-PSNeuronTraining $net $xor -Patience 3 } '*ValidationData*'
}
Test 'a saved network answers the same after loading' {
    $file = Join-Path ([IO.Path]::GetTempPath()) "psneuron-$([guid]::NewGuid()).json"
    try {
        $net = New-PSNeuronNetwork -Inputs 3 -Hidden 5, 4 -Outputs 2 -Activation tanh -OutputActivation Softmax -Seed 9
        Export-PSNeuronNetwork $net $file
        $copy = Import-PSNeuronNetwork $file
        Assert ((LargestWeightGap $net $copy) -eq 0) 'Weights changed.'
        Assert ($copy.OutputActivation -eq 'Softmax' -and $copy.Activation -eq 'tanh') 'Settings changed.'
        '{"a":1}' | Set-Content $file
        AssertThrows { Import-PSNeuronNetwork $file } '*not a PSNeuron*'
    }
    finally { Remove-Item $file -ErrorAction Ignore }
}
Test 'wrong shapes and bad numbers are refused clearly' {
    $net = New-PSNeuronNetwork -Inputs 2 -Outputs 1
    AssertThrows { Get-PSNeuronPrediction $net 1, 2, 3 } '*expects 2 inputs*'
    AssertThrows { New-PSNeuronDataset -Rows @((1, 2), (1, 2, 3)) -InputCount 1 } '*different width*'
    AssertThrows { New-PSNeuronDataset -Rows @(, (1, 2)) -InputCount 2 } '*no answer*'
    AssertThrows { New-PSNeuronDataset -Rows @(, ([float]::NaN, 1)) -InputCount 1 } '*not a number*'
}

Write-Host 'Lessons'
Test 'the network reads most unseen handwritten digits' {
    $digits = Import-PSNeuronDigit
    Assert ($digits.Train.Count -eq 1500 -and $digits.Test.Count -eq 297) 'Unexpected row counts.'
    $net = New-PSNeuronNetwork -Inputs 64 -Hidden 24 -Outputs 10 -Activation tanh -OutputActivation Softmax -LearningRate 0.02 -Seed 1
    $null = Invoke-PSNeuronTraining $net $digits.Train -Epochs 25
    $script:digitNet = $net
    $score = $net.Accuracy($digits.Test)
    Write-Host ('        {0:P1} correct' -f $score)
    Assert ($score -gt 0.88) "Only $score correct."
}
Test 'pen strokes become digits the network can read' {
    $strokes = @{
        0 = , (0.5, 0.1, 0.3, 0.2, 0.22, 0.5, 0.3, 0.8, 0.5, 0.9, 0.7, 0.8, 0.78, 0.5, 0.7, 0.2, 0.5, 0.1)
        1 = , (0.42, 0.25, 0.52, 0.1, 0.52, 0.9)
        2 = , (0.28, 0.28, 0.4, 0.12, 0.62, 0.14, 0.7, 0.32, 0.55, 0.58, 0.28, 0.88, 0.75, 0.88)
        3 = , (0.3, 0.15, 0.55, 0.1, 0.7, 0.25, 0.6, 0.42, 0.45, 0.48, 0.65, 0.55, 0.72, 0.72, 0.55, 0.9, 0.28, 0.85)
        4 = (0.5, 0.1, 0.25, 0.55, 0.78, 0.55), (0.6, 0.35, 0.58, 0.9)
        6 = , (0.6, 0.1, 0.4, 0.3, 0.3, 0.6, 0.38, 0.85, 0.58, 0.88, 0.7, 0.7, 0.58, 0.55, 0.36, 0.62)
        7 = , (0.25, 0.12, 0.75, 0.12, 0.55, 0.5, 0.42, 0.9)
    }
    $wrong = foreach ($d in $strokes.Keys) {
        $lines = [float[][]]@($strokes[$d] | ForEach-Object { , [float[]]$_ })
        $guess = [PSNeuron.FastNetwork]::Largest($script:digitNet.Predict([PSNeuron.DigitGrid]::FromStrokes($lines)))
        if ($guess -ne $d) { "$d read as $guess" }
    }
    Assert (@($wrong).Count -le 1) ($wrong -join ', ')
}
Test 'faults stand out from healthy server readings' {
    $random = [Random]::new(1)
    $healthy = [float[][]]@(New-PSNeuronServerReading -Count 1500 -Random $random)
    $data = [PSNeuron.Dataset]::new($healthy, $healthy)
    $net = New-PSNeuronNetwork -Inputs 6 -Hidden 8, 2, 8 -Outputs 6 -Activation tanh -LearningRate 0.1 -Seed 1
    $null = Invoke-PSNeuronTraining $net $data -Epochs 150
    $scores = @($healthy | ForEach-Object { Get-PSNeuronSurprise $net $_ } | Sort-Object)
    $limit = $scores[[int]($scores.Count * 0.99)]
    foreach ($fault in 'RunawayProcess', 'SlowReplies') {
        $caught = @(New-PSNeuronServerReading -Count 200 -Fault $fault -Random $random | Where-Object { (Get-PSNeuronSurprise $net $_) -gt $limit }).Count
        Assert ($caught -ge 190) "Caught only $caught of 200 ($fault)"
    }
    $flagged = @(New-PSNeuronServerReading -Count 400 -Random $random | Where-Object { (Get-PSNeuronSurprise $net $_) -gt $limit }).Count
    Assert ($flagged -le 20) "$flagged of 400 healthy readings were flagged"
}
Test 'causes are found in reports with other wording' {
    $lesson = Import-PSNeuronReport
    $net = New-PSNeuronNetwork -Inputs $lesson.Names.Count -Hidden 12 -Outputs $lesson.Causes.Count -Activation tanh -OutputActivation Softmax -LearningRate 0.02 -Seed 1
    $null = Invoke-PSNeuronTraining $net $lesson.Data -Epochs 60
    Write-Host ('        {0:P0} of {1} unseen reports' -f $net.Accuracy($lesson.Test), $lesson.Tests.Count)
    Assert ($net.Accuracy($lesson.Test) -ge 0.85) "Only $($net.Accuracy($lesson.Test))"
    foreach ($c in $lesson.Causes) { Assert ($lesson.Advice[$c].Fix -and $lesson.Advice[$c].Check) "$c has no check or no fix." }
    $answer = @(Get-PSNeuronCause $net $lesson 'curl: (60) SSL certificate problem: certificate has expired')
    Assert ($answer[0].Cause -eq 'Expired certificate' -and $answer[0].Words -contains 'expired') "It said $($answer[0].Cause) because of $($answer[0].Words)"
    $same = @($lesson.Tests | Where-Object { $_.Text -in $lesson.Learn.Text })
    Assert (-not $same.Count) 'A test report is also a practice report.'
}
Test 'seeing more words back makes better guesses' {
    $text = Get-Content (Join-Path $root 'data' 'next-word.txt')
    $score = foreach ($back in 1, 3) {
        $lesson = New-PSNeuronTextLesson $text -LookBack $back
        $net = New-PSNeuronNetwork -Inputs $lesson.Data.InputCount -Hidden 16 -Outputs $lesson.Names.Count -Activation tanh -OutputActivation Softmax -LearningRate 0.05 -Seed 1
        $null = Invoke-PSNeuronTraining $net $lesson.Data -Epochs 25
        $net.Accuracy($lesson.Test)
    }
    Write-Host ('        unseen words right: {0:P0} with one word back, {1:P0} with three' -f $score[0], $score[1])
    Assert ($score[1] -gt $score[0] + 0.05) 'Looking further back did not help.'
    $next = @(Get-PSNeuronNextWord $net $lesson 'if the name is wrong , the browser shows a')
    Assert ($next[0].Word -eq 'warning') "It expected $($next[0].Word)"
}
Test 'a whole file as one text gives the same lesson as its lines' {
    $file = Join-Path $root 'data' 'next-word.txt'
    $whole = New-PSNeuronTextLesson "# A heading`n$([IO.File]::ReadAllText($file))"
    Assert ($whole.Data.Count -eq (New-PSNeuronTextLesson (Get-Content $file)).Data.Count) 'A heading at the top changed what is learned.'
}
Test 'text without enough to learn from is refused' {
    foreach ($bad in { New-PSNeuronTextLesson 'too short.' }, { Import-PSNeuronReport (Join-Path $root 'data' 'digits.csv') }) {
        $said = try { $null = & $bad; '' } catch { "$_" }
        Assert ($said -match 'needs') "It said: $said"
    }
}
Test 'every dot pattern can be separated' {
    foreach ($p in 'Circle', 'Moons', 'Spiral', 'Corners') {
        $dots = New-PSNeuronDataset -Rows (Get-PSNeuronDotData -Pattern $p) -InputCount 2
        $net = New-PSNeuronNetwork -Inputs 2 -Hidden 10, 10 -Outputs 1 -Activation tanh -LearningRate 0.1 -Seed 1
        $null = Invoke-PSNeuronTraining $net $dots -Epochs 4000
        Assert ($net.Accuracy($dots) -gt 0.95) "$p reached only $($net.Accuracy($dots))"
    }
}

Test 'one neuron can learn the alert lesson' {
    $data = New-PSNeuronDataset -Rows (Get-PSNeuronAlertData) -InputCount 2
    $net = New-PSNeuronNetwork -Inputs 2 -Outputs 1 -LearningRate 0.5 -Seed 1
    $null = Invoke-PSNeuronTraining $net $data -Epochs 300
    Assert ($net.Accuracy($data) -eq 1) "Accuracy $($net.Accuracy($data))"
}
Test 'advice names the state and changes nothing' {
    $data = New-PSNeuronDataset -Rows (Get-PSNeuronXorData) -InputCount 2
    $net = New-PSNeuronNetwork -Inputs 2 -Outputs 1 -LearningRate 0.5 -Seed 1
    Assert ((Get-PSNeuronAdvice $net $data).State -eq 'New') 'An untrained network was not recognized.'
    $null = $net.TrainFor($data, 500, 10000)
    $before = $net.CloneWeights()[0] -join ','
    $advice = Get-PSNeuronAdvice $net $data
    Assert ($advice.State -eq 'NoHidden' -and $advice.Try[0].Hidden) "It said $($advice.State)"
    Assert (($net.CloneWeights()[0] -join ',') -eq $before) 'Asking for advice changed the weights.'
}
Test 'a race treats every setting the same' {
    $data = New-PSNeuronDataset -Rows (Get-PSNeuronDotData) -InputCount 2
    $race = New-PSNeuronRace $data -By Size -LearningRate 0.1 -Epochs 200 -Starts 3
    while (-not $race.Run(20)) { }
    foreach ($lane in $race.Lanes) { foreach ($n in $lane.Networks) { Assert ($n.Epoch -eq 200) "$($lane.Label) ran $($n.Epoch) epochs" } }
    $result = @(Get-PSNeuronRaceResult $race)
    Assert ($result.Count -eq 4 -and $result[0].ReadyAt -eq 0 -and $result[3].Learned -gt $result[0].Learned) 'The results make no sense.'
}

Test 'the attention network works out its corrections correctly' {
    $data = [PSNeuron.MapLesson]::Make(5, 3, 0, $false)
    $net = [PSNeuron.AttentionMap]::new(1)
    $gap = $net.CheckGradients($data.Inputs[0], $data.Targets[0])
    Assert ($gap -lt 0.01) "They are off by $gap"
    $sum = ($net.LookOf(33) | Measure-Object -Sum).Sum
    Assert ([math]::Abs($sum - 1) -lt 1e-4) "The shares of what a square looks at add up to $sum"
}
Test 'straightening undoes a turned camera' {
    $scene = [PSNeuron.Road]::Scene([Random]::new(2), 3, 0)
    $right = [PSNeuron.Road]::See($scene, 0)
    $gap = { param($row) $sum = 0.0; for ($i = 0; $i -lt 64; $i++) { $sum += [math]::Abs($row[$i] - $right[$i]) }; $sum }
    foreach ($turned in -10, 10) {
        $seen = [PSNeuron.Road]::See($scene, $turned)
        $before = & $gap $seen; $after = & $gap ([PSNeuron.Road]::Straighten($seen, $turned))
        Assert ($after -lt $before / 3) "Off by $before before and $after after"
    }
}
Test 'a car behind the truck is hidden, and beside it is not' {
    $c = [PSNeuron.Crossing]@{ TruckX = 0; CarX = 0; Speed = 6 }
    Assert $c.Hidden(0) 'The car can be seen through the truck.'
    $c.CarX = 13.4
    Assert (-not $c.Hidden(0)) 'The car beside the truck is hidden.'
    Assert ($c.Queue(8, 0).Count -eq 8 * [PSNeuron.Crossing]::Seen) 'The queue has the wrong length.'
}
if ($script:failed) { Write-Host "`n$($script:failed) failed" -ForegroundColor Red; exit 1 }
Write-Host "`nAll tests passed" -ForegroundColor Green
