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
        Intro      = 'Separate two colours of dots. Pick a pattern, or left-click for a red dot and right-click for a blue one. Then train and watch the border bend to fit.'
        Kind       = 'Classification again. Spam filters and medical screening work the same way, with more inputs than two.'
        Hidden     = @(8, 8); Activation = 'tanh'; Output = 'Sigmoid'; LearningRate = 0.1
        InputNames = @('across', 'up'); OutputNames = @('red?')
        View       = 'Map'; Score = 'Accuracy'; RaceEpochs = 600; Sizes = @(@(), @(2), @(8), @(8, 8))
        Buttons    = @('Circle', 'Moons', 'Spiral', 'Corners', 'Clear')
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
    Disk   = @{
        Title      = 'Disk space forecast'
        Tab        = 'Disk forecast'
        Intro      = 'When will the disk be full? The network learns the daily changes from the past, then rolls forward. The last days are hidden from it, so you can see how good the guess was. The sample is made up; load your own CSV to try real numbers.'
        Kind       = 'This is forecasting: predicting a number instead of picking a group.'
        Hidden     = @(8); Activation = 'tanh'; Output = 'Linear'; LearningRate = 0.01
        InputNames = @(7..1 | ForEach-Object { "$_ ago" }); OutputNames = @('next')
        View       = 'Series'; Score = $null; RaceEpochs = 200; Sizes = @(@(), @(2), @(8), @(16))
        Buttons    = @('Load CSV...', 'Disk size...')
    }
    Sine   = @{
        Title      = 'Sine wave'
        Tab        = 'Sine wave'
        Intro      = 'Guess the next point of a wave from the last four. The red line feeds the network its own guesses, so small mistakes add up as it goes.'
        Kind       = 'Forecasting in its simplest form, on a pattern without any surprises.'
        Hidden     = @(6); Activation = 'tanh'; Output = 'Linear'; LearningRate = 0.05
        InputNames = @('4 ago', '3 ago', '2 ago', '1 ago'); OutputNames = @('next')
        View       = 'Series'; Score = $null; RaceEpochs = 200; Sizes = @(@(), @(2), @(6))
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

function Set-DiskSeries([double[]]$Series, [double]$Limit) {
    $hidden = [math]::Min(28, [int][math]::Floor($Series.Count * 0.2))
    $known = $Series[0..($Series.Count - $hidden - 1)]
    $app.Forecaster = New-PSNeuronForecaster -Series $known -Window 7
    $app.DiskSeries = $Series
    $app.DiskLimit = $Limit
    $app.Data = $app.Forecaster.Data
}

function Import-DiskCsv([string]$Path) {
    # Uses the last column in which every value is a number.
    $rows = @(Import-Csv -LiteralPath $Path)
    if ($rows.Count -lt 25) { throw 'The file needs at least 25 rows, one per day, oldest first.' }
    $names = @($rows[0].PSObject.Properties.Name)
    [array]::Reverse($names)
    foreach ($name in $names) {
        $numbers = [Collections.Generic.List[double]]::new()
        foreach ($row in $rows) {
            $v = 0.0
            if (-not [double]::TryParse($row.$name, 'Float', [cultureinfo]::InvariantCulture, [ref]$v) -or -not [double]::IsFinite($v)) { break }
            $numbers.Add($v)
        }
        if ($numbers.Count -eq $rows.Count) { return , $numbers.ToArray() }
    }
    throw 'No column in this file holds a number on every row.'
}

function Initialize-LessonData {
    $app.Test = $null
    $app.Sample = 0
    switch ($app.LessonName) {
        'Neuron' { Set-DotData @(Get-PSNeuronAlertData) }
        'XOR' { Set-DotData @(Get-PSNeuronXorData) }
        'Dots' { Set-DotData @(Get-PSNeuronDotData -Pattern Circle) }
        'Digits' {
            if (-not $app.DigitData) { $app.DigitData = Import-PSNeuronDigit }
            $app.Data = $app.DigitData.Train
            $app.Test = $app.DigitData.Test
        }
        'Health' {
            $app.Fault = 'None'
            $app.HealthLimit = 0
            $rows = ConvertTo-Jagged @(New-PSNeuronServerReading -Count 1000 -Random ([Random]::new(1)))
            $app.Data = [PSNeuron.Dataset]::new($rows, $rows)
            $app.Reading = $rows[0]
        }
        'Disk' {
            $file = Join-Path $PSScriptRoot '..' 'data' 'disk-usage.csv'
            Set-DiskSeries (Import-DiskCsv $file) 500
        }
        'Sine' {
            $app.SineRows = @(Get-PSNeuronSineForecastData -Window 4 -Count 60)
            $app.Data = New-PSNeuronDataset -Rows $app.SineRows -InputCount 4
        }
    }
}

function Set-DigitExamples([int]$Count) {
    # Fewer examples make it easy to see a network memorize instead of learn.
    $app.Data = if ($Count -lt $app.DigitData.Train.Count) { $app.DigitData.Train.Slice(0, $Count) } else { $app.DigitData.Train }
    $app.Order = $null
}

function Get-SampleInput {
    # The inputs currently shown flowing through the network.
    switch ($app.LessonName) {
        'Digits' {
            if ($view.Digits.HasDrawing) { return , [PSNeuron.DigitGrid]::FromStrokes($view.Digits.GetStrokes()) }
            return , $app.Test.Inputs[$app.Sample % $app.Test.Count]
        }
        'Health' { return , $app.Reading }
    }
    if (-not $app.Data) { return , [float[]](0.5, 0.5) }
    , $app.Data.Inputs[$app.Sample % $app.Data.Count]
}

function Get-SampleLabel {
    switch ($app.LessonName) {
        'Digits' {
            if ($view.Digits.HasDrawing) { return 'your drawing' }
            return "test digit $($app.Sample % $app.Test.Count + 1) (a $([PSNeuron.FastNetwork]::Largest($app.Test.Targets[$app.Sample % $app.Test.Count])))"
        }
        'Health' { return 'the latest reading' }
    }
    if (-not $app.Data) { return 'the middle of the map' }
    "example $($app.Sample % $app.Data.Count + 1) of $($app.Data.Count)"
}

function Get-DiskOutlook([double[]]$Ahead) {
    # Counts from the last real value, because the hidden days have already passed.
    $passed = $app.DiskSeries.Count - $app.Forecaster.Series.Count
    if ($app.DiskSeries[-1] -ge $app.DiskLimit) { return 'The disk is already past its size.' }
    for ($i = $passed; $i -lt $Ahead.Count; $i++) {
        if ($Ahead[$i] -ge $app.DiskLimit) { return "Forecast: full in about $($i - $passed + 1) days" }
    }
    "Forecast: not full within $($Ahead.Count - $passed) days"
}

function Update-LessonView([switch]$Full) {
    # Full redoes the slower parts. They are skipped on most frames while training.
    switch ($app.Lesson.View) {
        'Map' {
            $view.Map.SetLesson($app.Predict, $app.Dots.ToArray())
        }
        'Digits' {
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
        'Series' {
            if (-not $Full) { return }
            if ($app.LessonName -eq 'Sine') {
                $actual = [double[]]@($app.SineRows[0][0..3]; foreach ($r in $app.SineRows) { $r[4] })
                $guess = [double[]]@((, [double]::NaN) * 4; foreach ($x in $app.Data.Inputs) { $app.Net.Predict($x)[0] })
                $recent = [Collections.Generic.List[float]]::new([float[]]$app.SineRows[-1][1..4])
                $ahead = [double[]]@(for ($i = 0; $i -lt 40; $i++) {
                        $next = $app.Net.Predict($recent.ToArray())[0]
                        $recent.RemoveAt(0); $recent.Add($next); $next
                    })
                $view.Series.Limit = [double]::NaN
                $view.Series.HiddenFrom = -1
                $view.Series.Hint = 'Red: the network carries on alone'
            }
            else {
                $f = $app.Forecaster
                $actual = $app.DiskSeries
                $guess = [double[]]@((, [double]::NaN) * 8; for ($r = 0; $r -lt $f.Data.Count; $r++) {
                        $f.Series[$r + 7] + $app.Net.Predict($f.Data.Inputs[$r])[0] * $f.Spread + $f.Mean
                    })
                $f.Network = $app.Net
                $ahead = [double[]]@(Get-PSNeuronForecast $f -Steps ($actual.Count - $f.Series.Count + 90))
                if ($app.Net.Epoch) {
                    # How far off the days are that the network never saw. Remembers the best moment so far.
                    $hidden = $actual.Count - $f.Series.Count
                    $miss = (0..($hidden - 1) | ForEach-Object { [math]::Abs($ahead[$_] - $actual[$f.Series.Count + $_]) } | Measure-Object -Average).Average
                    $app.Miss = $miss
                    if (-not $app.BestMiss -or $miss -lt $app.BestMiss.Miss) { $app.BestMiss = @{ Miss = $miss; Epoch = $app.Net.Epoch } }
                }
                # An untrained network can shoot off the page, so the picture stops at a sensible height.
                $span = [math]::Max($app.DiskLimit, ($actual | Measure-Object -Maximum).Maximum) * 1.3
                $view.Series.Limit = $app.DiskLimit
                $view.Series.Unit = 'GB'
                $view.Series.HiddenFrom = $f.Series.Count
                $view.Series.Hint = if ($app.Net.Epoch) { Get-DiskOutlook $ahead } else { 'Train to get a forecast' }
                $ahead = [double[]]@($ahead | ForEach-Object { if ($_ -gt $span -or $_ -lt 0) { [double]::NaN } else { $_ } })
            }
            $view.Series.SetSeries($actual, $guess, $ahead)
        }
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
            if ($app.LessonName -eq 'Digits') { $view.Digits.Clear(); Update-Sample; $view.Digits.ShowAnswer([float[]]::new(10)); return }
            Stop-Training
            Set-DotData @()
            Update-Everything
            Set-Note 'Empty map' 'Left-click for red dots, right-click for blue ones. You need some of each.'
        }
        'Test digit' { $app.Sample = Get-Random -Maximum $app.Test.Count; Show-TestDigit }
        'Learn from 60' { Stop-Training; Set-DigitExamples 60; Reset-Network; Set-Note '60 examples' 'A fresh network that only gets to see 60 pictures. Train it, then compare how it does on pictures it has never seen.' }
        'Learn from 1,500' { Stop-Training; Set-DigitExamples 1500; Reset-Network; Set-Note '1,500 examples' 'A fresh network with all the practice pictures. The 297 test pictures stay hidden from it.' }
        'Healthy' { $app.Fault = 'None'; Add-Reading; Set-Note 'Healthy' 'Readings rise and fall together, so the network can repeat them.' }
        'Runaway process' { $app.Fault = 'RunawayProcess'; Add-Reading; Set-Note 'Runaway process' 'CPU is busy although there are few requests. 72% CPU is fine on its own. The mismatch is what gives it away.' }
        'Slow replies' { $app.Fault = 'SlowReplies'; Add-Reading; Set-Note 'Slow replies' 'Replies are slow although the server is quiet. A fixed limit on reply time would miss it.' }
        'Load CSV...' {
            $dialog = [Windows.Forms.OpenFileDialog]@{ Filter = 'CSV files (*.csv)|*.csv'; Title = 'One row per day, oldest first' }
            if ($dialog.ShowDialog($form) -eq 'OK') {
                try {
                    $series = Import-DiskCsv $dialog.FileName
                    Set-DiskSeries $series ([math]::Ceiling(($series | Measure-Object -Maximum).Maximum * 1.25))
                    $app.Sample = 0
                    Reset-Network
                    Set-Note 'Your data' "$($series.Count) days loaded. Set the disk size, then press Train."
                }
                catch { Set-Note 'That file did not work' "$_" }
            }
            $dialog.Dispose()
        }
        'Disk size...' {
            $size = Read-Number 'Disk size in GB' $app.DiskLimit
            if ($null -ne $size) { $app.DiskLimit = $size; Update-LessonView -Full }
        }
    }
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
