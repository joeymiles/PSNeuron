# Drives the real window without anyone watching. Started by: app/Start-PSNeuron.ps1 -SmokeTest
$script:windowFailures = 0
function Check([string]$Name, [scriptblock]$Body) {
    try { & $Body; Write-Host "  ok    $Name" }
    catch { $script:windowFailures++; Write-Host "  FAIL  $Name`n        $_ $($_.ScriptStackTrace)" }
}
function Confirm-That($Condition, [string]$Message) { if (-not $Condition) { throw $Message } }
function Invoke-Click($Button) { [Windows.Forms.Control].GetMethod('OnClick', [Reflection.BindingFlags]'NonPublic,Instance').Invoke($Button, @(, [EventArgs]::Empty)) }
function Test-Drawing($Control) {
    # Fails if drawing throws, or if the picture is a single flat color.
    $picture = $Control.Snapshot()
    try {
        $seen = [Collections.Generic.HashSet[int]]::new()
        for ($x = 0; $x -lt $picture.Width; $x += 5) { for ($y = 0; $y -lt $picture.Height; $y += 5) { $null = $seen.Add($picture.GetPixel($x, $y).ToArgb()) } }
        $seen.Count -gt 3
    }
    finally { $picture.Dispose() }
}
function Invoke-Training-For([double]$Seconds) {
    $sldSpeed.Value = 1e9
    Start-Training
    $end = $app.Clock.Elapsed.TotalSeconds + $Seconds
    while ($app.Clock.Elapsed.TotalSeconds -lt $end) { Invoke-Frame }
    Stop-Training
}

function Test-GuideFits([string]$Name) {
    $g = $guide.CreateGraphics()
    # Reported right away and counted, so that one long text doesn't hide the others.
    try {
        if ($guide.TextHeight($g) -gt $guide.TextRoom) {
            $script:windowFailures++
            Write-Host "  FAIL  the text of $Name needs $([int]$guide.TextHeight($g)) pixels and has $($guide.TextRoom)"
        }
    }
    finally { $g.Dispose() }
    $right = ($guideButtons | ForEach-Object Right | Measure-Object -Maximum).Maximum
    Confirm-That ($right -le $guide.Width) "The buttons of $Name do not fit."
}
function Test-CarFits([string]$Name) {
    # Everything a step shows has to draw, and all its words and buttons have to fit.
    $g = $car.Guide.CreateGraphics()
    try {
        $tall = @{ guide = $car.Guide.TextHeight($g), $car.Guide.TextRoom }
        foreach ($b in 'Facts', 'Bars') { if ($car[$b].Visible) { $tall[$b] = $car[$b].ContentHeight($g), $car[$b].Height } }
    }
    finally { $g.Dispose() }
    foreach ($k in $tall.Keys) { if ($tall[$k][0] -gt $tall[$k][1]) { $script:windowFailures++; Write-Host "  FAIL  $Name, $k needs $([int]$tall[$k][0]) pixels and has $($tall[$k][1])" } }
    Confirm-That (($car.Buttons | ForEach-Object Right | Measure-Object -Maximum).Maximum -le $car.Guide.Width) "The buttons of $Name do not fit."
    foreach ($v in $car.Front, $car.Left, $car.Middle, $car.Right, $car.Facts, $car.Bars, $car.Pipeline) { if ($v.Visible) { Confirm-That (Test-Drawing $v) "$Name left $($v.GetType().Name) blank." } }
}
function Complete-Race([string]$By) {
    # The comparison without opening its window, which would wait for someone to close it.
    New-CompareWindow
    Start-Race $By
    $end = $app.Clock.Elapsed.TotalSeconds + 40
    while ($compare.Race -and -not $compare.Finished -and $app.Clock.Elapsed.TotalSeconds -lt $end) { Update-Race }
}

$form.Opacity = 0
$form.ShowInTaskbar = $false
$form.Show()
try {
    foreach ($key in $lessons.Keys) {
        Check "$key opens, trains and draws" {
            Open-Lesson $key
            $before = $app.Net.Loss($app.Data)
            Invoke-Training-For 3
            $after = $app.Net.Loss($app.Data)
            Confirm-That ($after -lt $before * 0.8) "Loss went from $before to $after"
            foreach ($c in $network, $lossView, $view[$app.Lesson.View], $weightList, $note, $header) { Confirm-That (Test-Drawing $c) "$($c.GetType().Name) is blank" }
        }
    }
    Check 'the digit lesson reads a drawn 7 and scores well' {
        Open-Lesson Digits
        Invoke-Training-For 3
        Confirm-That ($app.Net.Accuracy($app.Test) -gt 0.87) "Accuracy $($app.Net.Accuracy($app.Test))"
        $press = [Reflection.BindingFlags]'NonPublic,Instance'
        $d = $view.Digits
        $side = [math]::Min($d.Width - (Px 32), $d.Height - (Px 238)); $left = ($d.Width - $side) / 2; $top = Px 38
        $points = @((0.25, 0.15), (0.5, 0.14), (0.78, 0.13), (0.68, 0.35), (0.58, 0.55), (0.48, 0.75), (0.4, 0.92))
        for ($i = 0; $i -lt $points.Count; $i++) {
            $e = [Windows.Forms.MouseEventArgs]::new('Left', 1, [int]($left + $side * $points[$i][0]), [int]($top + $side * $points[$i][1]), 0)
            [PSNeuron.Ui.DigitView].GetMethod($(if ($i) { 'OnMouseMove' } else { 'OnMouseDown' }), $press).Invoke($d, @(, $e))
        }
        Confirm-That ([PSNeuron.FastNetwork]::Largest($app.Values[-1]) -eq 7) "Read it as $([PSNeuron.FastNetwork]::Largest($app.Values[-1]))"
        Invoke-LessonButton Clear
        Confirm-That (-not $d.HasDrawing) 'Clear left the drawing.'
    }
    Check 'server faults turn the verdict to unusual' {
        Open-Lesson Health
        Invoke-Training-For 6
        $odd = foreach ($fault in 'Healthy', 'Runaway process', 'Slow replies') {
            $count = 0
            foreach ($i in 1..20) { Invoke-LessonButton $fault; if ((Get-PSNeuronSurprise $app.Net $app.Reading) -gt $app.HealthLimit) { $count++ } }
            $count
        }
        Confirm-That ($app.HealthLimit -gt 0 -and $odd[0] -le 3 -and $odd[1] -ge 17 -and $odd[2] -ge 17) "Flagged $($odd -join ', ') of 20 each"
    }
    Check 'the troubleshooting lesson finds causes, shows why, and can load your own reports' {
        Open-Lesson Fault
        $null = $app.Net.TrainFor($app.Data, 60, 20000)
        Update-Everything
        Confirm-That ($app.Net.Accuracy($app.Test) -ge 0.85) "Only $($app.Net.Accuracy($app.Test)) of the unseen reports."
        Confirm-That ($network.PlaceOf(0, $app.Shown[0]).X -gt 0) 'The words of the report are not drawn.'
        foreach ($small in $false, $true) {
            $size = $form.Size
            if ($small) { $form.Size = $form.MinimumSize }
            $g = $view.Fault.CreateGraphics()
            try {
                foreach ($i in 0..($app.Reports.Tests.Count - 1)) {
                    $app.Sample = $i; Show-TestReport
                    $need = $view.Fault.ContentHeight($g)
                    if ($need -gt $view.Fault.Height) { $script:windowFailures++; Write-Host "  FAIL  the answer to report $($i + 1) needs $([int]$need) pixels and has $($view.Fault.Height)" }
                }
            }
            finally { $g.Dispose() }
            if (Get-Command Save-Step -ErrorAction Ignore) { Save-Step "fault $small" }
            Invoke-LessonButton 'Show map'
            Confirm-That (Test-Drawing $view.Fault) 'The map is blank.'
            $kept = $app.Net
            for ($i = 0; $i -lt 8; $i++) {
                Use-Network (New-Network)
                $null = $app.Net.TrainFor($app.Data, 15 * (1 + $i), 3000)
                Update-Everything
                $null = Test-Drawing $view.Fault
                Confirm-That ($view.Fault.DrawTime -lt 400) "Drawing the map takes $([int]$view.Fault.DrawTime) ms."
                Confirm-That ($view.Fault.NamesInTheWay -eq 0) "$($view.Fault.NamesInTheWay) names cover something on the map."
            }
            Use-Network $kept
            if (Get-Command Save-Step -ErrorAction Ignore) { Save-Step "fault map $small" }
            Invoke-LessonButton 'Show fix'
            $form.Size = $size
        }
        $view.Fault.Box.Text = 'deploy@web01: Permission denied (publickey).'
        Confirm-That ($app.Reports.Causes[[PSNeuron.FastNetwork]::Largest($app.Values[-1])] -eq 'Public key not on server') 'It misread a plain publickey error.'
        Invoke-LessonButton 'Unknown problem'
        Confirm-That ((Get-KnownCause) -eq -1) 'The unknown problem did not show.'
        if (Get-Command Save-Step -ErrorAction Ignore) { Save-Step 'fault unknown' }
        $view.Fault.Box.Text = ''
        Confirm-That (Test-Drawing $view.Fault) 'An empty report draws nothing.'
        $file = [IO.Path]::GetTempFileName()
        try {
            'Report,Cause,Fix' | Set-Content $file
            1..8 | ForEach-Object { "the red lamp blinks and the pump stops,No water,Fill the tank"; "the green lamp blinks and the fan is loud,Dust,Clean the fan" } | Add-Content $file
            $own = Import-PSNeuronReport $file
        }
        finally { Remove-Item $file }
        Set-ReportLesson $own; Reset-Network; Show-TestReport
        $null = $app.Net.TrainFor($app.Data, 200, 5000)
        Update-Everything
        Confirm-That ($app.Net.Accuracy($app.Test) -eq 1) 'Reports of your own were not learned.'
    }
    Check 'only the digit lesson offers its 1,500 pictures as a cure for memorizing' {
        foreach ($each in 'Fault', 'Words', 'Digits') {
            Open-Lesson $each
            $null = Invoke-Training 1 1000
            if ($each -eq 'Digits') {
                Show-Advice (@{ State = 'Memorizing'; Title = 'It is memorizing'; Text = 'Text'; Why = 'Why'; Try = @(); Mood = 'Slow' })
                Confirm-That (-not ($guideButtons | Where-Object Text -eq 'Learn from 1,500')) 'It offers the 1,500 pictures it already has.'
                Set-DigitExamples 60
            }
            Show-Advice (@{ State = 'Memorizing'; Title = 'It is memorizing'; Text = 'Text'; Why = 'Why'; Try = @(); Mood = 'Slow' })
            $offered = [bool]($guideButtons | Where-Object Text -eq 'Learn from 1,500')
            Confirm-That ($offered -eq ($each -eq 'Digits')) "$each offers it: $offered"
        }
    }
    Check 'the next word lesson learns, writes, and is warned about training too long' {
        Open-Lesson Words
        $null = $app.Net.TrainFor($app.Data, 25, 20000)
        Update-Everything
        Update-Coach -Now
        Confirm-That ($app.Net.Accuracy($app.Test) -gt 0.45) "Only $($app.Net.Accuracy($app.Test)) of the unseen words."
        Confirm-That ($guide.Heading -eq 'It has learned how these sentences go') "The coach said: $($guide.Heading)"
        Test-GuideFits 'the coach on words'
        foreach ($i in 1..3) {
            $view.Words.Box.Text = ''
            Invoke-LessonButton 'Write on'
            while ($app.Writing -gt 0) { Step-Writing }
            Write-Host "          it wrote: $($view.Words.Box.Text)"
            Confirm-That ([PSNeuron.Words]::OfText($view.Words.Box.Text).Count -ge 3) 'It wrote next to nothing.'
        }
        $view.Words.Box.Text = 'the browser frobs the'
        if (Get-Command Save-Step -ErrorAction Ignore) { Save-Step 'words' }
        $app.BestUnseen = @{ Loss = $app.Unseen / 2; Epoch = 5 }
        Update-Coach -Now
        Confirm-That ($guide.Heading -eq 'It has trained for too long') "The coach said: $($guide.Heading)"
        Test-GuideFits 'the warning about training too long'
        Invoke-LessonButton 'Look back 1'
        $null = $app.Net.TrainFor($app.Data, 20, 20000)
        Update-Everything
        Update-Coach -Now
        Confirm-That ($guide.Heading -eq 'One word is too little to go on') "The coach said: $($guide.Heading)"
        Test-GuideFits 'the coach on one word'
        Invoke-Click $guideButtons[0]
        Confirm-That ($app.Running -and $app.TextLesson.LookBack -eq 3) 'The button did nothing.'
        Stop-Training
        foreach ($by in -1, 1, 1) { Move-Sample $by }
        Confirm-That ($note.Note -match 'next word here is') 'The arrows did nothing.'
    }
    Check 'weights changed by hand are explained, seen by the coach, and can be undone' {
        Open-Lesson Neuron
        Invoke-Training-For 1
        $weights = $app.Net.GetNeuronWeights(0, 0) -join ' '
        $epochs = $app.Net.Epoch
        Edit-Neuron Randomize
        Confirm-That ($guide.Heading -like 'You gave*' -and $app.Net.Loss($app.Data) -gt 0) "The guide says $($guide.Heading)"
        Test-GuideFits 'a neuron with new weights'
        if ([math]::Abs($app.Net.Loss($app.Data) - $app.Net.LossHistory[-1]) -gt 0.01) { Confirm-That (-not [double]::IsNaN($lossView.Now)) 'The graph hides the new loss.' }
        Edit-Neuron ClearBias
        Confirm-That ($guide.Heading -like 'You set the bias*') "The guide says $($guide.Heading)"
        Test-GuideFits 'a bias set to 0'
        Confirm-That (-not ($guideButtons | Where-Object Text -eq 'Compare before and after')) 'It offers a comparison that can show nothing.'
        Invoke-Click ($guideButtons | Where-Object Text -eq 'Undo')
        Confirm-That (($app.Net.GetNeuronWeights(0, 0) -join ' ') -eq $weights -and $app.Net.Epoch -eq $epochs) 'Undo did not bring the weights back.'
        Confirm-That ([double]::IsNaN($lossView.Now) -and -not $app.Change) 'The change is still there after Undo.'
        # A change of settings and a change by hand, one after the other, are undone together.
        $rate = $app.Net.LearningRate
        $sldRate.Value = 2.0
        $before = Get-Setup; $app.Net.LearningRate = 2.0; Show-RateChange $before
        Edit-Neuron ClearBias
        Confirm-That ($guideButtons | Where-Object Text -eq 'Compare before and after') 'The new learning rate cannot be compared.'
        Undo-Change
        Confirm-That (($app.Net.GetNeuronWeights(0, 0) -join ' ') -eq $weights -and [math]::Abs($app.Net.LearningRate - $rate) -lt 1e-6) 'Undo forgot one of the two changes.'
        Edit-Neuron Randomize
        Invoke-Click ($guideButtons | Where-Object Text -eq 'Back to the coach')
        Confirm-That ($guide.Heading -eq $app.Advice.Title) 'The coach did not come back.'
        # Damage by hand must not be praised, and training clears the verdict again.
        Open-Lesson Neuron
        Invoke-Training-For 1
        $app.Net.SetWeight(0, 0, 0, -10); $app.Moved = 'Weights'
        Update-Everything; Update-Coach -Now
        Confirm-That ($app.Advice.State -eq 'Edited' -and $guide.Heading -like "It hasn't trained*") "The coach says $($guide.Heading)"
        Test-GuideFits 'a damaged network'
        Invoke-Training-For 1
        Update-Coach -Now
        Confirm-That ($app.Advice.State -ne 'Edited') 'The coach still talks about the change after training.'
    }
    Check 'the coach notices a dot in the wrong place' {
        Open-Lesson Dots
        $null = $app.Net.TrainFor($app.Data, 2000, 5000)
        Update-Everything; Update-Coach -Now
        Confirm-That ($guide.Body -like '*100%*') "The coach says $($guide.Body)"
        $view.Map.GetType().GetField('DotAdded', [Reflection.BindingFlags]'NonPublic,Instance').GetValue($view.Map).Invoke(0.5, 0.5, 0)
        Confirm-That ($guide.Body -notlike '*100%*') "The coach still says $($guide.Body)"
        # A new dot changes no weights, and a new curve doesn't either.
        foreach ($i in 1..12) { $view.Map.GetType().GetField('DotAdded', [Reflection.BindingFlags]'NonPublic,Instance').GetValue($view.Map).Invoke(0.5, 0.5, 0) }
        Confirm-That ($guide.Heading -eq "It hasn't learned from the new dots yet") "The coach says $($guide.Heading)"
        Test-GuideFits 'new dots'
        Update-Everything
        $app.Moved = 'Activation'
        Update-Coach -Now
        Confirm-That ($app.Advice.Why -like 'The weights are the same*') "The coach says $($app.Advice.Why)"
        Test-GuideFits 'a new curve'
    }
    Check 'an empty drawing pad and the network show the same' {
        Open-Lesson Digits
        Confirm-That (($app.Values[0] -join ' ') -eq ($app.Test.Inputs[0] -join ' ') -and -not $view.Digits.IsEmpty) 'The first digit is only in one of the two.'
        Invoke-LessonButton Clear
        Confirm-That ($view.Digits.IsEmpty -and ($app.Values[0] | Measure-Object -Sum).Sum -eq 0) 'The network still sees a digit.'
        Confirm-That ((Get-SampleLabel) -eq 'an empty picture') "The label says $(Get-SampleLabel)"
    }
    Check 'the readable engine says how far it is' {
        Open-Lesson Words
        $cmbEngine.SelectedIndex = 1
        try {
            Start-Training
            for ($i = 0; $i -lt 6; $i++) { Invoke-Frame }
            Stop-Training
            Confirm-That ($app.Net.Epoch -eq 0 -and $note.Heading -like 'Stopped *% into epoch 1') "The note says $($note.Heading)"
            Confirm-That ($lblStats.Text -like 'Epoch 0 and *%*') "The numbers say $($lblStats.Text)"
        }
        finally { $cmbEngine.SelectedIndex = 0 }
    }
    Check 'neurons and layers can be added and removed' {
        Open-Lesson XOR
        $answers = foreach ($x in $app.Data.Inputs) { $app.Net.Predict($x)[0] }
        Invoke-Click $layerRows[0].More
        $i = 0
        foreach ($x in $app.Data.Inputs) { Confirm-That ([math]::Abs($app.Net.Predict($x)[0] - $answers[$i++]) -lt 1e-6) 'Adding a neuron changed the answers.' }
        Invoke-Click $btnAddLayer; Invoke-Click $btnAddLayer
        Confirm-That (($app.Net.GetSizes() -join ',') -eq '2,5,4,4,1') ($app.Net.GetSizes() -join ',')
        Confirm-That (-not $btnAddLayer.Enabled) 'A fourth layer was offered.'
        1..3 | ForEach-Object { Invoke-Click $btnDropLayer }
        Confirm-That (($app.Net.GetSizes() -join ',') -eq '2,1') ($app.Net.GetSizes() -join ',')
        Invoke-Step
        Confirm-That (Test-Drawing $network) 'The smallest network did not draw.'
    }
    Check 'editing a weight updates the answer and the loss at once' {
        Open-Lesson XOR
        $value = $app.Values[1][0]; $text = $lblStats.Text
        $weightList.SetWeights(@('a', 'b', 'bias'), $app.Net.GetNeuronWeights(0, 0))
        [PSNeuron.Ui.WeightList].GetMethod('Change', [Reflection.BindingFlags]'NonPublic,Instance').Invoke($weightList, @(2, 6.5))
        Confirm-That ([math]::Abs($app.Net.GetWeight(0, 0, 2) - 6.5) -lt 1e-5) "Weight is $($app.Net.GetWeight(0, 0, 2))"
        Confirm-That ($app.Values[1][0] -ne $value -and $lblStats.Text -ne $text) 'The screen kept the old numbers.'
    }
    Check 'the PowerShell engine trains from the window' {
        Open-Lesson XOR
        $cmbEngine.SelectedIndex = 1
        Invoke-Training-For 1
        Confirm-That ($app.Net.Epoch -gt 5) "Only $($app.Net.Epoch) epochs"
        $cmbEngine.SelectedIndex = 0
    }
    Check 'walking through follows a guess to the end' {
        foreach ($each in 'XOR', 'Digits') {
            Open-Lesson $each
            Start-Walk
            $steps = $app.Walk.Count
            for ($i = 0; $i -lt $steps; $i++) { $null = $network.Snapshot().Dispose(); Step-Walk }
            Confirm-That ($steps -gt 10 -and -not $app.Walk) "$steps steps"
        }
    }
    Check 'pointing at a neuron and a connection explains them' {
        Open-Lesson XOR
        $p = $network.PlaceOf(1, 2)
        Confirm-That (($network.Find($p.X, $p.Y) -join ',') -eq '1,2,-1') 'Missed the neuron.'
        $a = $network.PlaceOf(0, 0); $b = $network.PlaceOf(1, 0)
        $hit = $network.Find([int](($a.X + $b.X) / 2), [int](($a.Y + $b.Y) / 2))
        Confirm-That (($hit -join ',') -eq '1,0,0') "Hit $($hit -join ',')"
        Confirm-That ((Get-WeightNote 1 0 0) -and (Get-WeightNote 1 0 2) -like 'Bias*' -and (Get-NeuronNote 2 0)) 'An explanation is empty.'
    }
    Check 'an empty map can be drawn on and trained' {
        Open-Lesson Dots
        Invoke-LessonButton Clear
        Start-Training
        Confirm-That (-not $app.Running) 'Training started with no data.'
        foreach ($d in (0.2, 0.2, 1), (0.8, 0.8, 0), (0.2, 0.3, 1), (0.7, 0.8, 0)) {
            $app.Dots.Add([float[]]$d); $app.Data = New-PSNeuronDataset -Rows $app.Dots.ToArray() -InputCount 2
        }
        Invoke-Training-For 1
        Confirm-That ($app.Net.Accuracy($app.Data) -eq 1) 'Could not separate four dots.'
    }
    Check 'a runaway learning rate is caught and explained' {
        # Outputs without a limit are the ones that blow up.
        Open-Lesson XOR
        $app.Net.OutputActivation = 'Linear'
        Set-Rate 5
        Invoke-Training-For 1
        Confirm-That (-not [double]::IsNaN($app.Net.Loss($app.Data))) 'The network was left broken.'
        $app.Net.OutputActivation = 'Linear'; Set-Rate 5; Start-Training
        foreach ($i in 1..30) { if ($app.Running) { Invoke-Frame } }
        Confirm-That ($app.Advice.State -eq 'BlewUp') "The coach said: $($app.Advice.Title)"
    }
    Check 'the coach spots a missing hidden layer, and its button fixes it' {
        Open-Lesson Dots
        $app.Hidden = @(); Reset-Network
        Invoke-Training-For 2
        Confirm-That ($app.Advice.State -eq 'NoHidden' -and $guide.Heading -eq $app.Advice.Title) "The coach said: $($guide.Heading)"
        Test-GuideFits 'NoHidden'
        Invoke-Click $guideButtons[0]
        Confirm-That ($app.Running -and $app.Hidden.Count -eq 1) 'The button did nothing.'
        Invoke-Training-For 3
        Confirm-That ($app.Advice.Mood -eq 'Good') "Then the coach said: $($guide.Heading)"
    }
    Check 'every lesson introduction fits' {
        foreach ($key in $lessons.Keys) { Open-Lesson $key; Test-GuideFits $key }
    }
    Check 'everything still fits in the smallest window' {
        $size = $form.Size
        $form.Size = $form.MinimumSize
        try {
            foreach ($key in $lessons.Keys) { Open-Lesson $key; Test-GuideFits "$key, small" }
            for ($c = 0; $c -lt $chapters.Count; $c++) {
                for ($s = 0; $s -lt $chapters[$c].Steps.Count; $s++) {
                    Start-Course $c $s
                    Test-GuideFits "chapter $($c + 1), step $($s + 1), small"
                    if (-not (Get-CourseStep).Task) { continue }
                    $app.Course.Done = $true
                    Update-CourseText
                    Test-GuideFits "chapter $($c + 1), step $($s + 1), small and done"
                }
            }
            Confirm-That ($btnCourse.Left -gt ($tabs.Values | ForEach-Object Right | Measure-Object -Maximum).Maximum) 'The tabs run into the Courses button.'
            if (Get-Command Save-Step -ErrorAction Ignore) { Save-Step 'small'; Stop-Course; Open-Lesson Digits; Save-Step 'small digits' }
        }
        finally { Stop-Course; $form.Size = $size }
    }
    Check 'every step of the course can be done, and its text fits' {
        Start-Course
        $count = ($chapters | ForEach-Object { $_.Steps.Count } | Measure-Object -Sum).Sum
        for ($n = 1; $n -le $count; $n++) {
            $step = Get-CourseStep
            $name = "chapter $($app.Course.Chapter + 1), step $($app.Course.Step + 1)"
            Test-GuideFits $name
            if ($step.Task) {
                foreach ($i in 1..5) { Invoke-Frame }
                Confirm-That (-not $app.Course.Done) "$name was done before it started."
                if ($step.Spot -or $step.SpotButton) { Confirm-That $app.Spot "$name points at nothing." }
                if ($step.Compare) { Complete-Race Activation } else { & $step.Show }
                $end = $app.Clock.Elapsed.TotalSeconds + 25
                while (-not $app.Course.Done -and $app.Clock.Elapsed.TotalSeconds -lt $end) {
                    # Training at full speed saves time here. The learner sees it slower.
                    if ($app.Running) { $sldSpeed.Value = 1e9 }
                    Invoke-Frame
                }
                Confirm-That $app.Course.Done "$name could not be finished: $($step.Title)"
                Test-GuideFits "$name, when done"
            }
            if (Get-Command Save-Step -ErrorAction Ignore) { Save-Step $name }
            Move-Course 1
        }
        Confirm-That (-not $app.Course) 'The course did not end.'
    }
    Check 'the comparison finishes and tells a story for every setting' {
        foreach ($key in 'Dots', 'Fault', 'Digits', 'Health', 'Words') {
            Open-Lesson $key
            foreach ($by in 'Activation', 'LearningRate', 'Size') {
                Complete-Race $by
                Confirm-That ($compare.Finished -and $compare.Results.Count -ge 3 -and $compare.Text.Note -match 'Why:') "$key $by did not finish."
                Confirm-That (Test-Drawing $compare.View) "$key $by drew nothing."
                if (Get-Command Save-Race -ErrorAction Ignore) { Save-Race "$key $by" }
            }
        }
    }
    Check 'every change is explained while you work, and can be undone' {
        $pick = [PSNeuron.Ui.Slider].GetMethod('Pick', [Reflection.BindingFlags]'NonPublic,Instance')
        $explains = { param($like)
            Confirm-That ($app.Change -and $guide.Heading -like $like) "The guide said: $($guide.Heading)"
            Test-GuideFits "the explanation '$($guide.Heading)'"
            if (Get-Command Save-Step -ErrorAction Ignore) { Save-Step "change $like" }
        }
        foreach ($small in $false, $true) {
            $size = $form.Size
            if ($small) { $form.Size = $form.MinimumSize }
            foreach ($key in $lessons.Keys) {
                Open-Lesson $key
                Invoke-Training-For 0.3
                $was = $app.Hidden -join ','; $wasRate = $app.Net.LearningRate; $loss = $app.Net.Loss($app.Data)
                if ($app.Hidden.Count) { Invoke-Click $btnDropLayer; & $explains 'You removed a hidden layer'; $app.Change = $null }
                Open-Lesson $key
                Invoke-Training-For 0.3
                $loss = $app.Net.Loss($app.Data)
                if ($app.Hidden.Count) {
                    Invoke-Click $layerRows[0].More; & $explains 'You added a neuron*'
                    Undo-Change; Invoke-Click $layerRows[0].Less; & $explains 'You removed a neuron*'; Undo-Change
                }
                if ($app.Hidden.Count -lt 3) { Invoke-Click $btnAddLayer; & $explains 'You added hidden layer*' }
                Invoke-Training-For 0.3
                Test-GuideFits "$key, while the change trains"
                Confirm-That ($guide.Heading -like 'You added*' -or $app.Hidden.Count -eq 3) 'Training took the explanation away.'
                if ($app.Change) { Undo-Change }
                Confirm-That (($app.Hidden -join ',') -eq $was) "Undo left $($app.Hidden -join ',') instead of $was"
                $pick.Invoke($sldRate, @(9)); & $explains 'You raised the learning rate*'
                $pick.Invoke($sldRate, @(0)); & $explains 'You lowered the learning rate*'
                Undo-Change
                Confirm-That ([math]::Abs($app.Net.LearningRate - $wasRate) -lt 1e-6 -and [math]::Abs($sldRate.Value - $wasRate) -lt 1e-6) 'Undo left another learning rate.'
                $cmbActivation.SelectedItem = 'ReLU'; & $explains 'You *ReLU*'
                Undo-Change
                Confirm-That (-not $app.Change -and $app.Net.Activation -eq $app.Lesson.Activation) 'Undo left another activation.'
            }
            $form.Size = $size
        }
    }
    Check 'a change can be compared with what came before, and the winner taken over' {
        Open-Lesson XOR
        Invoke-Click $btnDropLayer
        Complete-Race Change
        Confirm-That ($compare.Finished -and $compare.Text.Note -like 'Your change hurt here*') $compare.Text.Note
        Confirm-That ($compare.Use.Text -eq 'Go back to before') "The button says $($compare.Use.Text)"
        if (Get-Command Save-Race -ErrorAction Ignore) { Save-Race 'your change' }
        Undo-Change
        Complete-Race Activation
        $choice = $compare.Use.Tag
        Confirm-That ($choice.Label -in 'tanh', 'ReLU') "It offers $($choice.Label)"
        Use-Choice $choice
        Confirm-That ($app.Net.Activation -eq $choice.Label -and $cmbActivation.SelectedItem -eq $choice.Label -and $app.Change) 'The winner was not taken over.'
        Test-GuideFits 'the explanation of the winner'
    }
    Check 'the course can be paused anywhere and continues at the same step' {
        $app.Reached = 1
        Start-Course 1 2
        Invoke-Click $btnAddLayer
        Confirm-That ($app.Course -and $guide.Heading -like 'You added*') 'The course does not explain changes.'
        Invoke-Click ($guideButtons | Where-Object Text -eq 'Back to the course')
        Confirm-That ($guide.Heading -eq (Get-CourseStep).Title) 'The step did not come back.'
        foreach ($way in { Invoke-Click ($guideButtons | Where-Object Text -eq 'Pause course') }, { Invoke-Click $tabs.Digits }) {
            & $way
            Confirm-That (-not $app.Course) 'The course did not pause.'
            Test-GuideFits 'the coach during a pause'
            if (Get-Command Save-Step -ErrorAction Ignore) { Save-Step 'paused' }
            $back = $guideButtons | Where-Object Text -eq 'Continue course'
            Confirm-That $back 'There is no way back.'
            Invoke-Click $back
            Confirm-That ($app.Course.Chapter -eq 1 -and $app.Course.Step -eq 2 -and $app.LessonName -eq 'XOR') 'It went to another step.'
        }
        Confirm-That ($btnCompare.Visible -and $btnCompare.Enabled) 'Compare settings is missing during the course.'
        Stop-Course
        Update-CourseMenu
        $tick = "*$([char]0x2713)"
        Confirm-That ($courseMenu.Items[0].Text -eq 'Continue: chapter 2, step 3' -and $courseMenu.Items[2].Text -like $tick -and $courseMenu.Items[3].Text -notlike $tick) "The menu starts with $($courseMenu.Items[0].Text)"
        $courseMenu.Items[0].PerformClick()
        Confirm-That ($app.Course.Chapter -eq 1) 'The menu did not continue the course.'
        Stop-Course -Finished
        Confirm-That (-not ($guideButtons | Where-Object Text -eq 'Continue course')) 'A finished course still wants to go on.'
    }
    Check 'the car course can be done from start to end, and its text fits' {
        New-CarWindow
        $car.Window.Opacity = 0
        $car.Window.Show()
        try {
            $count = ($carStages | ForEach-Object { $_.Steps.Count } | Measure-Object -Sum).Sum
            for ($n = 1; $n -le $count; $n++) {
                $name = "car stage $($car.Stage + 1), step $($car.At + 1)"
                Test-CarFits $name
                if (@(Get-CarMissing).Count) {
                    Invoke-Click ($car.Buttons | Where-Object Text -eq 'Train')
                    $end = $app.Clock.Elapsed.TotalSeconds + 120
                    while ($car.Queue.Count -and $app.Clock.Elapsed.TotalSeconds -lt $end) { Invoke-CarFrame }
                    Confirm-That (-not @(Get-CarMissing).Count) "$name did not finish training."
                }
                if ($car.Step.Done) {
                    Confirm-That (-not (& $car.Step.Done)) "$name was done before it started."
                    & $car.Step.Show
                    Confirm-That (& $car.Step.Done) "$name could not be finished."
                }
                if ($car.Step.Drive) { while (-not $car.Crossing.Hidden($car.Ago)) { $car.Ago -= 0.25; if ($car.Ago -lt 0) { New-CarCrossing } }; Show-CarViews }
                Test-CarFits "$name, when done"
                if (Get-Command Save-Car -ErrorAction Ignore) { Save-Car $name }
                if ($n -lt $count) { Move-CarStep 1 }
            }
            $m = $car.Models
            $fixes = @(
                @('one shared network', 3, ($car.SeparateWork / $car.SharedWork), 2.9), @('a truck reported twice', 1, ($m.Separate.Scores[0][1] / $m.Separate.Scores[0][2]), 1.3),
                @('one map', $car.BestSeparate, $m.Map.Scores[0], ($car.BestSeparate + 0.12)), @('straightening', $m.Map.Scores[1], $m.Map.Scores[2], ($m.Map.Scores[1] + 0.05)),
                @('memory', $m.Glance.Scores[1], $m.Memory.Scores[1], ($m.Glance.Scores[1] + 0.25)))
            foreach ($f in $fixes) { Write-Host ('          {0}: {1:0.00} and {2:0.00}' -f $f[0..2]); Confirm-That ($f[2] -ge $f[3]) "The course promises more than $($f[0]) delivered." }
            $car.Window.Close()
            New-CarWindow
            Confirm-That ($car.Stage -eq $carStages.Count - 1 -and -not @(Get-CarMissing).Count) 'Closing the window lost the place or the networks.'
            Confirm-That (($m.Shared.Scores | Measure-Object -Minimum).Minimum -gt 0.95) "The shared network answers $($m.Shared.Scores -join ', ')"
        }
        finally { $car.Window.Close() }
    }
}
finally { $form.Close() }
if ($script:windowFailures) { Write-Host "`n$($script:windowFailures) failed" } else { Write-Host "`nThe window passed" }
