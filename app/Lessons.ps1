# The lessons. Each one says what network to start with, where its data comes from,
# and what to show beside the network.

# RaceEpochs and Sizes are what the comparison window uses.

$lessons = [ordered]@{
    Neuron = @{
        Title      = 'One neuron'
        Tab        = 'One neuron'
        Intro      = 'Which servers need attention? Each dot is a made-up server: further right is busier, further up has more errors. One neuron can learn where to draw the line.'
        Kind       = 'This is classification: sorting things into groups.'
        Hidden     = @(); Activation = 'tanh'; Output = 'Sigmoid'; LearningRate = 0.5
        InputNames = @('load', 'errors'); OutputNames = @('alert?')
        View       = 'Map'; Score = 'Accuracy'; RaceEpochs = 300; Sizes = @(@(), @(2), @(8))
    }
    XOR    = @{
        Title      = 'XOR'
        Tab        = 'XOR puzzle'
        Intro      = 'Say 1 when exactly one input is 1. No single straight line can split the red corners from the blue ones, so the network needs a hidden layer. Press Train.'
        Kind       = 'Classification, and the classic example of a problem one neuron can''t solve.'
        Hidden     = @(4); Activation = 'Sigmoid'; Output = 'Sigmoid'; LearningRate = 0.5
        InputNames = @('input A', 'input B'); OutputNames = @('answer')
        View       = 'Map'; Score = 'Accuracy'; RaceEpochs = 3000; Sizes = @(@(), @(2), @(4), @(8))
    }
    Dots   = @{
        Title      = 'Decision map'
        Tab        = 'Decision map'
        Intro      = 'Separate two colors of dots. Pick a pattern, or left-click for a red dot and right-click for a blue one. Then train and watch the border bend to fit.'
        Kind       = 'Classification again. Spam filters and medical screening work the same way, with more inputs than two.'
        Hidden     = @(8, 8); Activation = 'tanh'; Output = 'Sigmoid'; LearningRate = 0.1
        InputNames = @('across', 'up'); OutputNames = @('red?')
        View       = 'Map'; Score = 'Accuracy'; RaceEpochs = 600; Sizes = @(@(), @(2), @(8), @(8, 8))
        Buttons    = @('Circle', 'Moons', 'Spiral', 'Corners', 'Clear')
    }
    Fault  = @{
        Title      = 'Troubleshooting'
        Tab        = 'Troubleshooting'
        Intro      = 'On the decision map, two numbers placed a dot, and the network found the border between two colors. Here a support report is the dot. Each word it contains is one input, and the network finds the borders between eight causes of certificate and SSH trouble.'
        Kind       = 'Classification again, with more inputs and more answers. The network picks a cause. The fix was written by a person.'
        Hidden     = @(12); Activation = 'tanh'; Output = 'Softmax'; LearningRate = 0.02; Speed = 10
        InputNames = $null; OutputNames = $null; OnlyActive = $true
        View       = 'Fault'; Score = 'Unseen reports right'; RaceEpochs = 60; Sizes = @(@(), @(2), @(4), @(12))
        Buttons    = @('New report', 'Unknown problem', 'Show map', 'Load CSV...')
    }
    Digits = @{
        Title      = 'Handwritten digits'
        Tab        = 'Digits'
        Intro      = 'Learn to read numbers from 1,500 real handwritten examples. Train for a few seconds, then draw your own digit. The score uses 297 digits it has never seen.'
        Kind       = 'Image recognition. Banks and post offices used networks like this early on to read checks and addresses.'
        Hidden     = @(24); Activation = 'tanh'; Output = 'Softmax'; LearningRate = 0.02
        InputNames = $null; OutputNames = @(0..9 | ForEach-Object { "$_" }); InputPicture = 8
        View       = 'Digits'; Score = 'Unseen digits read'; RaceEpochs = 30; Sizes = @(@(), @(2), @(8), @(24))
        Buttons    = @('Clear', 'Test digit', 'Learn from 60', 'Learn from 1,500')
    }
    Health = @{
        Title      = 'Server health'
        Tab        = 'Server health'
        Intro      = 'Learn what normal looks like, then notice when it changes. The network squeezes six readings through two neurons and tries to repeat them. When it can''t, something is odd. The readings are made up.'
        Kind       = 'This is anomaly detection. The same idea is used to notice card fraud and failing machines.'
        Hidden     = @(8, 2, 8); Activation = 'tanh'; Output = 'Sigmoid'; LearningRate = 0.1
        InputNames = @('CPU', 'memory', 'disk', 'network', 'requests', 'reply time'); OutputNames = @('CPU', 'memory', 'disk', 'network', 'requests', 'reply time')
        View       = 'Health'; Score = $null; RaceEpochs = 60; Sizes = @(@(8, 1, 8), @(8, 2, 8), @(8, 4, 8))
        Buttons    = @('Healthy', 'Runaway process', 'Slow replies')
    }
    Words  = @{
        Title      = 'Next word'
        Tab        = 'Next word'
        Intro      = 'Give it a few words and it guesses the next one. It learns from about 100 short sentences on certificates and keys, one word at a time. Then it can write by itself: guess a word, add it, and guess again.'
        Kind       = 'Chat assistants are trained on the same task, with billions of weights and far more text. This one has a few thousand, so it can only echo its sentences.'
        Hidden     = @(16); Activation = 'tanh'; Output = 'Softmax'; LearningRate = 0.05; Speed = 3
        InputNames = $null; OutputNames = $null; OnlyActive = $true
        View       = 'Words'; Score = 'Unseen words right'; RaceEpochs = 40; Goal = 0.55; Sizes = @(@(), @(2), @(8), @(16))
        Buttons    = @('Write on', 'Look back 1', 'Look back 3', 'Load text...')
    }
}

function ConvertTo-Jagged([object[]]$Rows) {
    $out = [float[][]]::new($Rows.Count)
    for ($i = 0; $i -lt $Rows.Count; $i++) { $out[$i] = [float[]]$Rows[$i] }
    , $out
}

function Set-DotData([object[]]$Rows) {
    $app.Dots = [Collections.Generic.List[float[]]]::new()
    foreach ($r in $Rows) { $app.Dots.Add([float[]]$r) }
    $app.Data = if ($app.Dots.Count) { New-PSNeuronDataset -Rows $app.Dots.ToArray() -InputCount 2 }
}

function Set-TextLesson($TextLesson) {
    # One input for each word at each place, and one output for each word that can come next.
    $app.TextLesson = $TextLesson
    $app.Lesson.InputNames = [string[]]@(foreach ($p in $TextLesson.LookBack..1) { foreach ($n in $TextLesson.Names) { "$n, $p back" } })
    $app.Lesson.OutputNames = $TextLesson.Names
    $app.Test = $TextLesson.Test
    Set-Practice $TextLesson.Data
}

function Set-LookBack([int]$Words) {
    Stop-Training
    Set-TextLesson (New-PSNeuronTextLesson $app.Text -LookBack $Words)
    Reset-Network
}

function Set-ReportLesson($Reports) {
    $app.Reports = $Reports
    $app.Lesson.InputNames = $Reports.Names
    $app.Lesson.OutputNames = $Reports.Causes
    $app.Test = $Reports.Test
    Set-Practice $Reports.Data
    $app.Places = $null
}

function Show-Report([string]$Text, [int]$Cause, [string]$Kind) {
    # Cause is the known answer: -1 for a problem outside the lesson, -2 when nobody has said.
    $app.Report = @{ Text = ($Text -replace "`r?`n", "`r`n"); Cause = $Cause; Kind = $Kind }
    $view.Fault.Box.Text = $app.Report.Text
}

function Get-KnownCause { if ($app.Report -and $view.Fault.Box.Text -eq $app.Report.Text) { $app.Report.Cause } else { -2 } }

function Initialize-LessonData {
    $app.Test = $null
    $app.Whole = $null
    $app.Check = $null
    $app.Own = $null
    $app.Sample = 0
    switch ($app.LessonName) {
        'Neuron' { Set-DotData @(Get-PSNeuronAlertData) }
        'XOR' { Set-DotData @(Get-PSNeuronXorData) }
        'Dots' { Set-DotData @(Get-PSNeuronDotData -Pattern Circle) }
        'Digits' {
            if (-not $app.DigitData) { $app.DigitData = Import-PSNeuronDigit }
            Set-Practice $app.DigitData.Train
            $app.Test = $app.DigitData.Test
        }
        'Health' {
            $app.Fault = 'None'
            $app.HealthLimit = 0
            $rows = ConvertTo-Jagged @(New-PSNeuronServerReading -Count 1000 -Random ([Random]::new(1)))
            $app.Data = [PSNeuron.Dataset]::new($rows, $rows)
            $app.Reading = $rows[0]
        }
        'Words' {
            $app.Text = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..' 'data' 'next-word.txt')
            $app.Writing = 0
            Set-TextLesson (New-PSNeuronTextLesson $app.Text -LookBack 3)
            $view.Words.Box.Text = 'the browser checks'
        }
        'Fault' {
            Set-ReportLesson (Import-PSNeuronReport)
            $view.Fault.ShowMap = $false
            Show-Report $app.Reports.Tests[0].Text $app.Reports.Tests[0].Cause 'test report 1'
        }
    }
}

function Set-DigitExamples([int]$Count) {
    # Fewer examples make it easy to see a network memorize instead of learn.
    Set-Practice $(if ($Count -lt $app.DigitData.Train.Count) { $app.DigitData.Train.Slice(0, $Count) } else { $app.DigitData.Train })
}

function Get-SampleInput {
    # The inputs currently shown flowing through the network.
    switch ($app.LessonName) {
        'Digits' {
            if ($view.Digits.HasDrawing) { return , [PSNeuron.DigitGrid]::FromStrokes($view.Digits.GetStrokes()) }
            if ($view.Digits.IsEmpty) { return , [float[]]::new(64) }
            return , $app.Test.Inputs[$app.Sample % $app.Test.Count]
        }
        'Health' { return , $app.Reading }
        'Words' { return , (ConvertTo-PSNeuronWordInput $app.TextLesson $view.Words.Box.Text) }
        'Fault' { return , [PSNeuron.Words]::Mark([PSNeuron.Words]::OfReport($view.Fault.Box.Text), $app.Reports.Known) }
    }
    if (-not $app.Data) { return , [float[]](0.5, 0.5) }
    , $app.Data.Inputs[$app.Sample % $app.Data.Count]
}

function Get-SampleLabel {
    switch ($app.LessonName) {
        'Digits' {
            if ($view.Digits.HasDrawing) { return 'your drawing' }
            if ($view.Digits.IsEmpty) { return 'an empty picture' }
            return "test digit $($app.Sample % $app.Test.Count + 1) (a $([PSNeuron.FastNetwork]::Largest($app.Test.Targets[$app.Sample % $app.Test.Count])))"
        }
        'Health' { return 'the latest reading' }
        'Words' { return 'your sentence' }
        'Fault' { if ((Get-KnownCause) -eq -2) { return 'your report' }; return $app.Report.Kind }
    }
    if (-not $app.Data) { return 'the middle of the map' }
    "example $($app.Sample % $app.Data.Count + 1) of $($app.Data.Count)"
}

function Update-Guesses {
    # The words it can see, and the ones it finds likeliest to come next.
    $t = $app.TextLesson; $shares = $app.Values[-1]
    $words = [PSNeuron.Words]::OfText($view.Words.Box.Text)
    $from = [array]::LastIndexOf($words, '.') + 1
    $seen = [string[]]@($words | Select-Object -Skip $from | Select-Object -Last $t.LookBack)
    $best = @(0..($shares.Count - 1) | Sort-Object { -$shares[$_] } | Select-Object -First 8)
    $view.Words.ShowGuess($t.LookBack, $seen, [bool[]]@($seen | ForEach-Object { $t.Known.ContainsKey($_) }), [string[]]$t.Names[$best], [double[]]$shares[$best], [bool]($app.Net.Epoch -or $app.Touched))
}

function Update-Causes([switch]$Full) {
    $r = $app.Reports; $shares = $app.Values[-1]
    $row = $app.Values[0]
    $best = @(0..($shares.Count - 1) | Sort-Object { -$shares[$_] } | Select-Object -First 3)
    $clues = [PSNeuron.Words]::Clues($app.Net, $row, $best[0])
    $on = @(for ($i = 0; $i -lt $row.Count; $i++) { if ($row[$i]) { $i } })
    # Words that hardly move the answer are left out.
    $decided = @($on | Where-Object { [math]::Abs($clues[$_]) -gt 0.1 } | Sort-Object { -[math]::Abs($clues[$_]) } | Select-Object -First 8)
    $said = @([PSNeuron.Words]::OfReport($view.Fault.Box.Text) | Select-Object -Unique).Count
    $known = Get-KnownCause
    $answer = switch ($known) { -2 { '' } -1 { 'None of its causes fits. It has to pick one anyway.' } default { if ($known -eq $best[0]) { 'Right. It had never seen this report.' } else { "Wrong. The cause was: $($r.Causes[$known])" } } }
    $advice = $r.Advice[$r.Causes[$best[0]]]
    # A fix for a problem that it can't know would only mislead.
    $showFix = $known -ne -1 -and $on.Count
    $view.Fault.ShowCauses([string[]]$r.Causes[$best], [double[]]$shares[$best], [string[]]@($decided | ForEach-Object { $r.Names[$_] }), [float[]]@($decided | ForEach-Object { $clues[$_] }),
        "knows $($on.Count) of $said words", $answer, $(if ($known -ge -1) { $known -eq $best[0] }), $(if ($showFix) { $advice.Check }), $(if ($showFix) { $advice.Fix }), [bool]($app.Net.Epoch -or $app.Touched))
    if ($view.Fault.ShowMap -and ($Full -or -not $app.Places -or $app.Frame % 3 -eq 0)) {
        $inside = [PSNeuron.Words]::Inside($app.Net, $r.Data.Inputs)
        $app.Places = [PSNeuron.Words]::Flatten($inside, $app.Places)
        $view.Fault.SetMap([PSNeuron.Words]::Place($inside, $app.Places), [int[]]$r.Learn.Cause, $r.Causes, [PSNeuron.Words]::Place([PSNeuron.Words]::Inside($app.Net, [float[][]]@(, $row)), $app.Places)[0])
        $null = $app.Net.Predict($row)
    }
}

function Add-Word([string]$Word) {
    $text = $view.Words.Box.Text.TrimEnd()
    # Only the newest sentences are kept, so the box doesn't fill up.
    if ($text.Length -gt 160 -and $text.EndsWith('.')) { $text = '' }
    $view.Words.Box.Text = if ($Word -in '.', ',') { "$text$Word" } elseif ($text) { "$text $Word" } else { $Word }
    $view.Words.Box.SelectionStart = $view.Words.Box.TextLength
    $view.Words.Box.ScrollToCaret()
}

function Step-Writing {
    # Guess a word, add it, and use the longer text for the next guess.
    $picked = [PSNeuron.Words]::Pick($app.Values[-1], 0.7, $app.Random)
    $word = $app.TextLesson.Names[$picked]
    $app.Writing--
    if ($word -eq '.') { $app.Writing = 0 }
    Add-Word $word
    if (-not $app.Writing) { $app.Wrote = $true; Set-Note 'It wrote that' 'Each word was picked by its chance, like drawing from a hat with more tickets for likely words. Press Write on again and it may turn out differently.' }
}

function Update-LessonView([switch]$Full) {
    # Full redoes the slower parts. They are skipped on most frames while training.
    switch ($app.Lesson.View) {
        'Map' {
            $view.Map.SetLesson($app.Predict, $app.Dots.ToArray())
        }
        'Digits' {
            $view.Digits.Trained = $app.Net.Epoch -or $app.Touched
            $view.Digits.ShowAnswer($app.Values[-1])
        }
        'Health' {
            if ($Full -and $app.Net.Epoch -ge 10) {
                $scores = [double[]]@(for ($i = 0; $i -lt 300; $i++) { Get-PSNeuronSurprise $app.Net $app.Data.Inputs[$i] })
                [array]::Sort($scores)
                # Surprises from before it knew anything would dwarf the rest of the chart.
                if (-not $app.HealthLimit) { $view.Health.Clear() }
                $app.HealthLimit = $scores[296] * 1.1
                $view.Health.Hint = 'Pick a fault below to see it react'
            }
            $view.Health.Limit = $app.HealthLimit
            $view.Health.Show($app.Lesson.InputNames, $app.Reading, $app.Values[-1], (Get-PSNeuronSurprise $app.Net $app.Reading), $false)
        }
        'Words' { Update-Guesses }
        'Fault' { Update-Causes -Full:$Full }
    }
}

function Invoke-LessonButton([string]$Name) {
    switch ($Name) {
        { $_ -in 'Circle', 'Moons', 'Spiral', 'Corners' } {
            Set-DotData @(Get-PSNeuronDotData -Pattern $Name)
            $app.Sample = 0
            if ($Name -eq 'Spiral' -and ($app.Hidden | Measure-Object -Sum).Sum -lt 20) { $app.Hidden = @(10, 10); $grown = ' A spiral is hard, so the network grew to two hidden layers of 10.' }
            Reset-Network
            Set-Note $Name "New dots, fresh network.$grown Press Train."
        }
        'Clear' {
            if ($app.LessonName -eq 'Digits') {
                $view.Digits.Clear()
                Update-Sample
                if (-not $app.Course -or (Get-CourseStep).Curve) { Update-Curve }
                return
            }
            Stop-Training
            $app.Change = $null
            Set-DotData @()
            Update-Everything
            Update-Coach -Now
            Set-Note 'Empty map' 'Left-click for red dots, right-click for blue ones. You need some of each.'
        }
        'Test digit' { $app.Sample = Get-Random -Maximum $app.Test.Count; Show-TestDigit }
        'Learn from 60' { Stop-Training; Set-DigitExamples 60; Reset-Network; Set-Note '60 examples' 'A fresh network that only gets to see 60 pictures. Train it, then compare how it does on pictures it has never seen.' }
        'Learn from 1,500' { Stop-Training; Set-DigitExamples 1500; Reset-Network; Set-Note '1,500 examples' 'A fresh network with all the practice pictures. The 297 test pictures stay hidden from it.' }
        'Healthy' { $app.Fault = 'None'; Add-Reading; Set-Note 'Healthy' 'Readings rise and fall together, so the network can repeat them.' }
        'Runaway process' { $app.Fault = 'RunawayProcess'; Add-Reading; Set-Note 'Runaway process' 'CPU is busy although there are few requests. A CPU this busy is fine on its own. The mismatch is what gives it away.' }
        'Slow replies' { $app.Fault = 'SlowReplies'; Add-Reading; Set-Note 'Slow replies' 'Replies are slow although the server is quiet. A fixed limit on reply time would miss it.' }
        'New report' {
            $app.Sample = ($app.Sample + 1) % $app.Reports.Tests.Count
            Show-TestReport
            Set-Note 'A new report' "One of $($app.Reports.Tests.Count) that were kept back. The network has never learned from it, so this is a fair test."
        }
        'Unknown problem' {
            if (-not $app.Reports.Others.Count) { Set-Note 'Nothing to show' 'Your file has no reports without a cause. Type a problem of another kind in the box instead.'; return }
            $app.Other = (1 + $app.Other) % $app.Reports.Others.Count
            Show-Report $app.Reports.Others[$app.Other] -1 'a problem of another kind'
            Set-Note 'A problem of another kind' 'It never learned about this. It can''t say "I don''t know", so it picks one of its causes anyway, and may sound very sure. Being sure and being right are two things.'
        }
        { $_ -in 'Show map', 'Show fix' } {
            $view.Fault.ShowMap = $Name -eq 'Show map'
            ($lessonButtons | Where-Object Text -eq $Name).Text = $(if ($view.Fault.ShowMap) { 'Show fix' } else { 'Show map' })
            $lessonButtons | ForEach-Object Invalidate
            Update-LessonView -Full
            if ($view.Fault.ShowMap) { Set-Note 'Reports as dots' "A map with $($app.Reports.Names.Count) directions, one per word, can't be drawn. This flattens what the last hidden layer says into two. Some groups overlap here that the network can still tell apart." }
        }
        'Load CSV...' {
            $file = Read-FileName 'CSV files (*.csv)|*.csv' 'A CSV with the columns Report and Cause'
            if ($file) {
                Stop-Training
                try {
                    Set-ReportLesson (Import-PSNeuronReport $file)
                    $app.Sample = 0
                    $app.Own = { "Your own reports are loaded. Each of the $($app.Reports.Names.Count) words they share is an input, and the network learns which words go with which of your $($app.Reports.Causes.Count) causes. $(if ($app.Reports.Tests.Count -eq 1) { 'One report is' } else { "$($app.Reports.Tests.Count) reports are" }) kept back as a test." }
                    Reset-Network
                    $lossView.ForgetEarlier()
                    Show-TestReport
                    Set-Note 'Your reports' "$($app.Reports.Learn.Count) to learn from, $($app.Reports.Tests.Count) kept back as a test, $($app.Reports.Causes.Count) causes. Press Train."
                }
                catch { Set-Note 'That file did not work' "$_ It also takes the optional columns Fix, and Use with Learn or Test." }
            }
        }
        'Write on' {
            $app.Writing = 14
            Set-Note 'Writing' 'It guesses a word, adds it, and guesses again from the longer text.'
        }
        'Look back 1' { Set-LookBack 1; Set-Note 'One word back' 'A fresh network that sees only the word before. After "the", nearly anything can follow. Train it and see how far it gets.' }
        'Look back 3' { Set-LookBack 3; Set-Note 'Three words back' 'A fresh network that sees the last three words, so it has three times as many inputs. Train it and compare.' }
        'Load text...' {
            $file = Read-FileName 'Text files (*.txt;*.md)|*.txt;*.md' 'Plain text with at least 12 sentences'
            if ($file) {
                Stop-Training
                try {
                    # A lesson of this size stays quick up to about 5,000 words.
                    $text = [IO.File]::ReadAllText($file)
                    $short = $text.Length -gt 30000
                    if ($short) { $text = $text.Substring(0, 30000) }
                    Set-TextLesson (New-PSNeuronTextLesson $text -LookBack $app.TextLesson.LookBack)
                    $app.Text = $text
                    $app.Own = { "Your own text is loaded. The network learns which word tends to follow the $(if ($app.TextLesson.LookBack -eq 1) { 'one' } else { $app.TextLesson.LookBack }) before it. Every sixth sentence is kept back as a test. Real text uses far more words than the sample, so expect a lower score." }
                    Reset-Network
                    $lossView.ForgetEarlier()
                    $view.Words.Box.Text = ''
                    Set-Note 'Your text' "$('{0:N0}' -f $app.Data.Count) places to learn from and $($app.TextLesson.Names.Count) different words.$(if ($short) { ' Only the first 30,000 characters are used.' }) Press Train."
                }
                catch { Set-Note 'That file did not work' "$_" }
            }
        }
    }
}

function Read-FileName([string]$Filter, [string]$Title) {
    $dialog = [Windows.Forms.OpenFileDialog]@{ Filter = $Filter; Title = $Title }
    try { if ($dialog.ShowDialog($form) -eq 'OK') { $dialog.FileName } } finally { $dialog.Dispose() }
}

function Show-TestReport {
    $i = $app.Sample % $app.Reports.Tests.Count
    Show-Report $app.Reports.Tests[$i].Text $app.Reports.Tests[$i].Cause "test report $($i + 1)"
}

function Add-Reading {
    $app.Reading = [float[]](New-PSNeuronServerReading -Fault $app.Fault -Random $app.Random)
    Update-Sample
    $view.Health.Show($app.Lesson.InputNames, $app.Reading, $app.Values[-1], (Get-PSNeuronSurprise $app.Net $app.Reading), $true)
}

function Show-TestDigit {
    $view.Digits.ShowSample($app.Test.Inputs[$app.Sample % $app.Test.Count])
    Update-Sample
    $view.Digits.ShowAnswer($app.Values[-1])
}
