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
function Test-CardFits($Card, [string]$Name) {
    $g = $Card.CreateGraphics()
    try {
        $need = $Card.ContentHeight($g)
        if ($need -gt $Card.Height) { $script:windowFailures++; Write-Host "  FAIL  $Name needs $([int]$need) pixels and has $($Card.Height)" }
        Confirm-That ($Card.Note -and $Card.Note -notmatch '\$|System\.|\{\d\}|  \S') "$Name reads: $($Card.Note)"
    }
    finally { $g.Dispose() }
}
function Test-ButtonsFit($Buttons, [string]$Name) {
    # The text of every button has to fit inside it.
    foreach ($b in $Buttons) {
        $need = [Windows.Forms.TextRenderer]::MeasureText($b.Text, $(if ($b.Primary) { $theme::Bold } else { $theme::Body })).Width - (Px 4)
        if ($need -gt $b.Width) { $script:windowFailures++; Write-Host "  FAIL  $Name, the button '$($b.Text)' needs $need pixels and has $($b.Width)" }
    }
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
    while (($compare.Race -or $By -eq 'Others') -and -not $compare.Finished -and $app.Clock.Elapsed.TotalSeconds -lt $end) { Update-Race }
}

$sliderPick = [PSNeuron.Ui.Slider].GetMethod('Pick', [Reflection.BindingFlags]'NonPublic,Instance')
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
                if ($step.Compare) { Complete-Race $(if ($step.Compare -is [string]) { $step.Compare } else { 'Activation' }) }
                elseif ($step.Scores) {
                    New-ScoreWindow
                    $null = $sliderPick.Invoke($scoreWindow.Limit, @(2))
                    $scoreWindow.Window.Dispose()
                    $app.Scored = $true
                }
                else { & $step.Show }
                $end = $app.Clock.Elapsed.TotalSeconds + 25
                while (-not $app.Course.Done -and $app.Clock.Elapsed.TotalSeconds -lt $end) {
                    # Training at full speed saves time here. The learner sees it slower.
                    if ($app.Running) { $sldSpeed.Value = 1e9 }
                    Invoke-Frame
                }
                Confirm-That $app.Course.Done "$name could not be finished: $($step.Title)"
                Test-GuideFits "$name, when done"
                # Silent neurons hold this one back, and the text has to say so.
                if ($step.Title -eq 'When neurons fall silent') { Confirm-That ($guide.AccessibleName -match '[1-9]\d* of 18' -and $guide.AccessibleName -notmatch '(100|9\d)% of the error') "It said: $($guide.AccessibleName)" }
            }
            if (Get-Command Save-Step -ErrorAction Ignore) { Save-Step $name }
            Move-Course 1
        }
        Confirm-That (-not $app.Course) 'The course did not end.'
    }
    Check 'the comparison finishes and tells a story for every setting' {
        foreach ($key in 'Dots', 'Fault', 'Digits', 'Health', 'Words') {
            Open-Lesson $key
            foreach ($by in 'Activation', 'LearningRate', 'Size', 'Method') {
                Complete-Race $by
                Confirm-That ($compare.Finished -and $compare.Results.Count -ge 3 -and $compare.Text.Note -match 'Why:') "$key $by did not finish."
                Confirm-That (Test-Drawing $compare.View) "$key $by drew nothing."
                Test-CardFits $compare.Text "the story of $key $by"
                if ($compare.Use.Text) { Test-ButtonsFit $compare.Use "$key $by" }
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
                foreach ($a in 'ReLU', 'Leaky ReLU', 'GELU') { $cmbActivation.SelectedItem = $a; & $explains "You * $a*" }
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
        Confirm-That ($choice.Label -in 'tanh', 'ReLU', 'Leaky ReLU', 'GELU') "It offers $($choice.Label)"
        Use-Choice $choice
        Confirm-That ($app.Net.Activation -eq $choice.Label -and $cmbActivation.SelectedItem -eq $choice.Label -and $app.Change) 'The winner was not taken over.'
        Test-GuideFits 'the explanation of the winner'
    }
    Check 'every option works, is explained, and can be undone' {
        foreach ($small in $false, $true) {
            $size = $form.Size
            if ($small) { $form.Size = $form.MinimumSize }
            Test-ButtonsFit @($btnCompare, $btnOptions, $btnScores) 'the side panel'
            foreach ($key in $lessons.Keys) {
                Open-Lesson $key
                New-OptionWindow
                $d = $optionWindow
                Test-CardFits $d.Card 'the welcome in More options'
                Test-ButtonsFit (@($d.Buttons) + $d.Usual + $d.Done) 'More options'
                Confirm-That (($d.Buttons | ForEach-Object Right | Measure-Object -Maximum).Maximum -lt $d.Card.Left) 'The buttons run into the explanation.'
                $buttons = @($d.Buttons | Where-Object Enabled)
                Confirm-That ($buttons.Count -eq $(if ($app.Test) { 27 } else { 24 })) "$key offers $($buttons.Count) choices."
                $d.Window.Dispose()
                for ($i = 0; $i -lt $buttons.Count; $i++) {
                    # Each one from a clean start, with a little training before and after.
                    $null = $app.Net.TrainFor($app.Data, 1, 1000)
                    $before = Get-Setup; $net = $app.Net; $rate = $sldRate.Value
                    New-OptionWindow
                    $b = @($optionWindow.Buttons | Where-Object Enabled)[$i]
                    Invoke-Click $b
                    $name = "$key, $($b.AccessibleName)"
                    Confirm-That $b.Checked "$name is not marked after a click."
                    Test-CardFits $optionWindow.Card $name
                    $optionWindow.Window.Dispose()
                    Use-Options $optionWindow.Options $optionWindow.StopAfter $optionWindow.Rate $optionWindow.PlainRate
                    $usual = $b.Tag.Choice.Value -eq $b.Tag.Row.Usual
                    Confirm-That ([bool]$app.Change -ne $usual -and $btnOptions.Checked -ne $usual) "$name was $(if ($app.Change) { 'announced' } else { 'not announced' })."
                    if ($usual) { continue }
                    Confirm-That ($btnOptions.Text -eq 'More options (1)') "The button says $($btnOptions.Text)"
                    Test-GuideFits $name
                    if ((Get-Command Save-Step -ErrorAction Ignore) -and $key -eq 'Words') { Save-Step "option $($b.AccessibleName -replace '[^\w ]') $small" }
                    Start-Training; Invoke-Frame; Stop-Training
                    Test-GuideFits "$name, while it trains"
                    Confirm-That ($app.Net.LossHistory.Count -and -not [double]::IsNaN($app.Net.LossHistory[-1])) "$name broke the network."
                    if (-not $app.Change) { continue }
                    Undo-Change
                    Confirm-That ((Test-SameSettings $before (Get-Setup)) -and [object]::ReferenceEquals($app.Net, $net) -and $sldRate.Value -eq $rate -and -not $btnOptions.Checked) "Undo did not bring back what was there before $name."
                    Confirm-That ($app.Net.GetOptions().Key -eq $before.Options.Key -and $app.Data.Count -eq $app.Whole.Count -or -not $app.Whole) "$name is still at work after Undo."
                }
            }
            $form.Size = $size
        }
    }
    Check 'several options together are listed, compared, kept by Reset and cleared by another lesson' {
        Open-Lesson Digits
        $null = $app.Net.TrainFor($app.Data, 2, 5000)
        New-OptionWindow
        foreach ($pick in @('Method', 'Adam'), @('Dropout', 0.25), @('WeightDecay', 0.01), @('StopAfter', 10), @('BatchSize', 8), @('Schedule', 'Warmup'), @('ClipAt', 1), @('Start', 'He')) { Set-Draft $pick[0] $pick[1] }
        $optionWindow.Window.Dispose()
        Confirm-That ($optionWindow.Rate -eq 0.005) "Adam got the rate $($optionWindow.Rate)"
        Use-Options $optionWindow.Options $optionWindow.StopAfter $optionWindow.Rate $optionWindow.PlainRate
        Confirm-That ($guide.Heading -eq 'You changed 8 options' -and $btnOptions.Text -eq 'More options (8)') "The guide says $($guide.Heading)"
        Test-GuideFits 'eight options at once'
        Test-CardFits $note 'the note on eight options'
        Test-ButtonsFit $btnOptions 'the side panel'
        Confirm-That ($app.Data.Count -eq 1200 -and $app.Check.Count -eq 300) "It learns from $($app.Data.Count) and checks with $($app.Check.Count)"
        $key = $app.Net.GetOptions().Key
        Complete-Race Change
        Confirm-That ($compare.Finished -and $compare.Race.Lanes[1].Networks[0].GetOptions().Key -eq $key) 'The comparison forgot the options.'
        Test-CardFits $compare.Text 'the story of the options'
        Reset-Network
        Confirm-That ($app.Net.GetOptions().Key -eq $key -and $app.Net.Watch) 'Reset forgot the options.'
        Invoke-Click $layerRows[0].More
        Confirm-That ($app.Net.GetOptions().Key -eq $key) 'Another neuron made it forget the options.'
        New-OptionWindow
        Invoke-Click $optionWindow.Usual
        $optionWindow.Window.Dispose()
        Use-Options $optionWindow.Options $optionWindow.StopAfter $optionWindow.Rate $optionWindow.PlainRate
        Confirm-That (-not (Test-OptionsOn) -and $sldRate.Value -eq 0.02 -and $app.Data.Count -eq 1500) 'The usual settings did not come back.'
        Use-Options ([PSNeuron.TrainingOptions]@{ Method = 'Momentum'; ScheduleEpochs = $app.Lesson.RaceEpochs }) 0 0.005 0.02
        Switch-Lesson XOR
        Confirm-That (-not (Test-OptionsOn) -and $app.Net.GetOptions().IsPlain -and $note.Note -like '*usual settings*') 'Another lesson kept the options.'
    }
    Check 'stopping early ends the training, brings back the best weights and says so' {
        foreach ($key in 'Words', 'Digits', 'Fault') {
            Open-Lesson $key
            Use-Options $app.Options 10 $sldRate.Value $sldRate.Value
            $app.Change = $null
            $sldSpeed.Value = 1e9
            Start-Training
            $end = $app.Clock.Elapsed.TotalSeconds + 60
            while ($app.Running -and $app.Clock.Elapsed.TotalSeconds -lt $end) { Invoke-Frame }
            $w = $app.Net.Watch
            Confirm-That (-not $app.Running -and $w.Stopped) "$key did not stop by itself."
            Confirm-That ([math]::Abs($app.Net.Loss($app.Check) - $w.Best) -lt 1e-6 -and $app.Net.Epoch -eq $w.BestEpoch + 10) "$key stopped at $($app.Net.Epoch), and its best was $($w.BestEpoch)."
            Confirm-That ($guide.Heading -eq 'It stopped by itself') "The coach says $($guide.Heading)"
            Test-GuideFits "the coach after $key stopped"
            Test-CardFits $note "the note after $key stopped"
            Confirm-That (Test-Drawing $lossView) 'The graph is blank.'
            $was = $app.Net.Epoch; $sldSpeed.Value = 1
            Invoke-Click ($guideButtons | Where-Object Text -eq 'Train')
            foreach ($i in 1..40) { if ($app.Net.Epoch -eq $was) { Invoke-Frame } }
            Confirm-That ($app.Net.Epoch -gt $was -and -not $w.Stopped) "It went from epoch $was to $($app.Net.Epoch), stopped $($w.Stopped), running $($app.Running)."
            Stop-Training
        }
        Invoke-Step
        Confirm-That ($note.Heading -like 'Epoch*' -or $app.Net.Watch.Stopped) "The note says $($note.Heading)"
    }
    Check 'the readable engine and the options stay out of each other''s way' {
        Open-Lesson XOR
        $cmbEngine.SelectedIndex = 1
        $o = $app.Options.Clone(); $o.Method = 'Momentum'
        Use-Options $o 0 0.2 0.5
        Confirm-That ($cmbEngine.SelectedIndex -eq 0 -and $note.Note -like '*readable*') 'The readable engine was asked for momentum.'
        Test-CardFits $note 'the note on the engine'
        $cmbEngine.SelectedIndex = 1
        Confirm-That ($cmbEngine.SelectedIndex -eq 0 -and $note.Heading -eq 'Still the C# engine') "The note says $($note.Heading)"
        Test-CardFits $note 'the note on the C# engine'
        Undo-Change
        foreach ($a in 'Leaky ReLU', 'GELU') {
            Set-Activation $a
            $cmbEngine.SelectedIndex = 1
            Invoke-Training-For 0.5
            Confirm-That ($cmbEngine.SelectedIndex -eq 1 -and $app.Net.Epoch -gt 2) "The readable engine did not train $a."
            $cmbEngine.SelectedIndex = 0
        }
    }
    Check 'the score card works in every lesson, before and after training' {
        foreach ($key in $lessons.Keys) {
            Open-Lesson $key
            foreach ($trained in $false, $true) {
                if ($trained) { $null = $app.Net.TrainFor($app.Data, $(if ($key -eq 'XOR') { 4000 } elseif ($key -in 'Neuron', 'Dots') { 300 } else { 30 }), 6000); Update-Everything }
                New-ScoreWindow
                $s = $scoreWindow
                foreach ($tab in @($s.Tabs)) {
                    Invoke-Click $tab
                    Confirm-That $tab.Checked "$key did not switch to $($tab.Text)."
                    foreach ($at in $(if ($s.HasLimit) { 0..10 } else { 0 })) {
                        if ($s.HasLimit) { $null = $sliderPick.Invoke($s.Limit, @($at)) }
                        Test-CardFits $s.Card "the score card of $key, $($tab.Text), trained $trained, limit $($s.Limit.Value)"
                    }
                    if ($key -eq 'Health' -and -not $trained) { Confirm-That ($s.Card.Heading -eq 'Nothing to score yet') $s.Card.Heading; continue }
                    Confirm-That (Test-Drawing $s.View) "The score card of $key is blank."
                    if (-not $trained) { Confirm-That ($key -eq 'Health' -or $s.Card.Note -like '*random weights*') $s.Card.Note }
                    if ($s.HasLimit) { $null = $sliderPick.Invoke($s.Limit, @($(if ($key -eq 'Health') { 4 } else { 5 }))) }
                    if (Get-Command Save-Window -ErrorAction Ignore) { Save-Window $s.Window "score $key $($tab.Text) $trained" }
                }
                Test-ButtonsFit $s.Tabs 'the score card'
                $s.Window.Dispose()
            }
        }
        # Fewer alarms can't find more faults.
        Open-Lesson Health
        $null = $app.Net.TrainFor($app.Data, 100, 8000); Update-Everything
        New-ScoreWindow
        $found = foreach ($at in 0, 4, 10) { $null = $sliderPick.Invoke($scoreWindow.Limit, @($at)); $scoreWindow.Result.Counts[1][1] }
        $alarms = foreach ($at in 0, 4, 10) { $null = $sliderPick.Invoke($scoreWindow.Limit, @($at)); $scoreWindow.Result.Counts[0][1] }
        $scoreWindow.Window.Dispose()
        Write-Host "          faults found $($found -join ', ') of 50, false alarms $($alarms -join ', ')"
        Confirm-That ($found[0] -ge $found[1] -and $found[1] -gt $found[2] -and $alarms[0] -gt $alarms[1] -and $alarms[1] -ge $alarms[2] -and $found[1] -ge 45) 'The limit does not do what the text says.'
    }
    Check 'the other methods learn in every lesson, and each card explains itself' {
        foreach ($key in $lessons.Keys) {
            foreach ($trained in $false, $true) {
                Open-Lesson $key
                if ($trained) { $null = $app.Net.TrainFor($app.Data, $app.Lesson.RaceEpochs, 6000); Update-Everything }
                Complete-Race Others
                Confirm-That $compare.Finished "$key did not finish."
                Test-CardFits $compare.Text "the story of the other methods in $key"
                Test-ButtonsFit $compare.Tabs 'the tabs of the comparison'
                Confirm-That (($compare.Tabs | ForEach-Object Right | Measure-Object -Maximum).Maximum -le $compare.Use.Left) 'The tabs run into the Use button.'
                if ($key -eq 'Health') { Confirm-That ($compare.Text.Heading -eq 'Nothing to compare here') $compare.Text.Heading; continue }
                foreach ($i in 0..4) {
                    $box = $compare.Methods.BoxOf($i)
                    $click = [Windows.Forms.MouseEventArgs]::new('Left', 1, [int]($box.X + $box.Width / 2), [int]($box.Y + 60), 0)
                    [PSNeuron.Ui.MethodView].GetMethod('OnMouseDown', [Reflection.BindingFlags]'NonPublic,Instance').Invoke($compare.Methods, @(, $click))
                    Confirm-That ($compare.Methods.Selected -eq $i -and $compare.Detail.Heading -eq "How it decides: $($compare.Cards[$i].Name)") "Card $i says $($compare.Detail.Heading)"
                    Test-CardFits $compare.Detail "$key, $($compare.Cards[$i].Name)"
                    if (Get-Command Save-Window -ErrorAction Ignore) { Save-Window $compare.Window "others $key $i $trained" }
                }
                Confirm-That (Test-Drawing $compare.Methods) "$key drew nothing."
            }
        }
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
