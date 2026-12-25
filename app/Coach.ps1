# The guide at the bottom of the window: the coach, which comments on the current run,
# and the window that compares settings. The course is in Course.ps1.

$activationNotes = @{
    Sigmoid = 'Squeezes any sum into 0 to 1. That suits a final yes or no. Between layers it learns slowly, because even at its steepest it passes on only a quarter of each correction.'
    tanh    = 'Squeezes any sum into -1 to 1. In the middle it is four times as steep as sigmoid, so corrections get through better and it usually learns faster.'
    ReLU    = 'Says 0 for any sum below zero and passes the rest on unchanged. Simple, quick and common in large networks. A neuron that is always below zero stops learning.'
}

function Get-NeuronSum([int]$Layer, [int]$Index) {
    $size = $app.Values[$Layer - 1].Count
    $sum = $app.Net.GetWeight($Layer - 1, $Index, $size)
    for ($i = 0; $i -lt $size; $i++) { $sum += $app.Net.GetWeight($Layer - 1, $Index, $i) * $app.Values[$Layer - 1][$i] }
    $sum
}

function Update-Curve {
    $l = $network.SelectedLayer
    if ($l -lt 1 -or $l -gt $app.Net.LayerCount) { return }
    $kind = if ($l -eq $app.Net.LayerCount) { $app.Net.OutputActivation } else { $app.Net.Activation }
    # Softmax compares all outputs with each other, so it has no curve of its own.
    if ($kind -eq 'Softmax') { $guide.SetCurve($null, [double]::NaN) } else { $guide.SetCurve($kind, (Get-NeuronSum $l $network.SelectedIndex)) }
}

function Set-GuideButtons([object[]]$Buttons) {
    # Each button is @{ Text; Click; Primary; Data }. Nothing changes while the same ones are showing.
    $key = @($Buttons | ForEach-Object { "$($_.Text)|$($_.Primary)" }) -join ';'
    if ($app.GuideKey -eq $key) {
        for ($i = 0; $i -lt $guideButtons.Count; $i++) { $guideButtons[$i].Tag = $Buttons[$i] }
        return
    }
    $app.GuideKey = $key
    # A button may be replacing itself, so the old ones go only after its click has finished.
    foreach ($b in $guideButtons) { $guide.Controls.Remove($b); $app.OldButtons.Add($b) }
    $guideButtons.Clear()
    foreach ($b in $Buttons) {
        $new = New-Button $b.Text { & $this.Tag.Click $this.Tag.Data } $guide -Primary:([bool]$b.Primary)
        $new.Tag = $b
        $guideButtons.Add($new)
    }
    Set-GuideLayout
}

function Set-GuideLayout {
    $guide.ButtonRoom = Px 38
    $x = Px 18
    foreach ($b in $guideButtons) {
        $font = if ($b.Primary) { $theme::Bold } else { $theme::Body }
        $width = [windows.Forms.TextRenderer]::MeasureText($b.Text, $font).Width + (Px 20)
        $b.SetBounds($x, $guide.Height - (Px 37), $width, (Px 29))
        $x += $width + (Px 8)
    }
}

function Show-Advice($Advice) {
    $app.Advice = $Advice
    if ($app.Course) { return }
    $edge = switch ($Advice.Mood) { 'Good' { $theme::Green } 'Slow' { $theme::Amber } 'Plain' { $theme::Blue } default { $theme::RedText } }
    $title = $Advice.Title; $text = $Advice.Text; $why = $Advice.Why
    $buttons = @()
    if ($Advice.State -eq 'New') {
        $title = $app.Lesson.Title; $text = "$($app.Lesson.Intro)`n$($app.Lesson.Kind)"
        $guide.Show('What this is', $title, $text, $null, $null, $false, $edge)
    }
    else {
        if ($app.LessonName -eq 'Health' -and $Advice.Mood -eq 'Good' -and (-not $app.Hidden.Count -or ($app.Hidden | Measure-Object -Minimum).Minimum -ge 6)) {
            $text = 'It repeats the readings very well, maybe too well.'
            $why = 'There is no narrow spot in the middle, so it can copy each reading straight across without learning how they belong together. It would copy a fault just as happily.'
        }
        $guide.Show('Coach', $title, $text, $why, $null, $false, $edge)
        foreach ($t in $Advice.Try) { $buttons += @{ Text = $t.Label; Click = { param($d) Invoke-Try $d }; Data = $t; Primary = -not $buttons.Count } }
        if ($Advice.State -eq 'Memorizing') { $buttons += @{ Text = 'Use all 1,500 examples'; Click = { Invoke-LessonButton 'Use all 1,500'; Start-Training }; Primary = $true } }
    }
    $buttons += @{ Text = 'Compare settings'; Click = { Show-Compare } }
    Set-GuideButtons $buttons
}

function Update-Coach([switch]$Now) {
    if (-not $app.Data) {
        $app.Advice = $null
        if (-not $app.Course) {
            $guide.Show('Coach', 'Nothing to learn from yet', 'Left-click the map for red dots and right-click for blue ones. A network needs examples of both.', $null, $null, $false, $theme::Blue)
            Set-GuideButtons @()
        }
        return
    }
    $advice = Get-PSNeuronAdvice $app.Net $app.Data -TestData $app.Test
    # While it trains, a verdict has to hold for two looks in a row, so the words don't flicker.
    if (-not $Now -and $app.Advice -and $advice.State -ne $app.Advice.State -and $advice.State -ne $app.Heard) { $app.Heard = $advice.State; return }
    $app.Heard = $advice.State
    Show-Advice $advice
}

function Set-Activation([string]$Name) {
    $app.Loading = $true
    $cmbActivation.SelectedItem = $Name
    $app.Loading = $false
    $app.Net.Activation = $Name
    $app.Classic = $null
}

function Set-Rate([double]$Rate) {
    $sldRate.Value = $Rate
    $app.Net.LearningRate = $Rate
    $app.Classic = $null
}

function Invoke-Try($Try) {
    # Does what the coach suggested and trains again, so the difference shows at once.
    Stop-Training
    if ($Try.LearningRate) { Set-Rate $Try.LearningRate }
    if ($Try.Activation) { Set-Activation $Try.Activation }
    if ($Try.Hidden) { $app.Hidden = @($Try.Hidden) }
    if ($Try.Fresh) { Reset-Network } else { $lossView.KeepAsEarlier() }
    Set-Note 'Trying it' "$($Try.Label). $(if ($Try.Fresh) { 'It starts again from new random weights, so the grey line shows the run before.' } else { 'It carries on from where it was.' })"
    Start-Training
}

# ---- comparing settings ----------------------------------------------------

function New-LessonRace([string]$By) {
    $p = @{ Data = $app.Data; By = $By; Hidden = [int[]]$app.Hidden; Activation = $cmbActivation.SelectedItem; OutputActivation = $app.Lesson.Output; LearningRate = $sldRate.Value; Epochs = $app.Lesson.RaceEpochs }
    if ($By -eq 'Size') { $p.Sizes = $app.Lesson.Sizes }
    New-PSNeuronRace @p
}

function Get-RaceStory([string]$By, [object[]]$Results) {
    # First what happened here, from the results. Then why, which holds in general.
    $best = @($Results | Where-Object { $_.ReadyAt -and $_.Worked * 2 -gt $_.Starts } | Sort-Object ReadyAt)
    $failed = @($Results | Where-Object { -not $_.ReadyAt })
    $story = if (-not $best.Count) { 'None of these got there in the time given. ' }
    elseif ($best.Count -gt 1 -and $best[1].ReadyAt -le $best[0].ReadyAt * 1.3) { "$($best[0].Label) and $($best[1].Label) were about equally quick here. " }
    else { "$($best[0].Label) got there first here, after $('{0:N0}' -f $best[0].ReadyAt) epochs. " }
    if ($failed.Count -and $best.Count) { $story += "$(($failed | ForEach-Object Label) -join ' and ') didn't get there in time. " }
    $risky = @($Results | Where-Object { $_.ReadyAt -and $_.Worked -lt $_.Starts })
    if ($risky.Count) { $story += "$($risky[0].Label) worked from only $($risky[0].Worked) of $($risky[0].Starts) random starts, so it depends on luck. " }
    $why = switch ($By) {
        'Activation' { 'Sigmoid passes on at most a quarter of each correction, and that shrinks with every layer. tanh and ReLU pass on up to all of it, so they usually learn sooner. ReLU neurons can fall silent for good, which is why it sometimes depends on the start.' }
        'LearningRate' { 'The learning rate is the size of each step. Small steps are safe but slow. Bigger ones are faster until they start stepping over the answer. The right size depends on the problem, so people try a few, as you just did.' }
        'Size' {
            if ($app.LessonName -eq 'Health') { 'The middle layer is a narrow gate. With one neuron there, too little gets through to rebuild six readings. The sample was made from two hidden causes, how busy the server is and how much disk it uses, so two neurons are enough.' }
            elseif ($best.Count -and $best[0].Label -eq 'no hidden layer') { 'Bigger is not always better. This problem can be solved by adding up the inputs with the right weights, so hidden layers add work and gain little.' }
            else { 'Each hidden neuron adds a bend to what the network can draw. Too few can''t make the shape, however long you train. Extra ones cost time and make it easier to memorize, so aim for just enough.' }
        }
    }
    # Sentences can start with a label such as "rate 0.1".
    $story = [regex]::Replace($story, '(^|\. )([a-z])', { param($m) $m.Value.ToUpper() })
    "$story`n`nWhy: $why"
}

function Update-Race {
    $race = $compare.Race
    if (-not $race -or $compare.Finished) { return }
    $finished = $race.Run(30)
    $compare.Frame++
    if (-not $finished -and $compare.Frame % 4) { return }
    $guess = [PSNeuron.Checkup]::new($race.Lanes[0].Networks[0], $race.Data, 2000).GuessLoss
    $results = if ($finished) { @(Get-PSNeuronRaceResult $race -TestData $app.Test) }
    $yesNo = $app.Lesson.Score
    $compare.View.ScoreTitle = if ($app.Test) { 'Unseen right' } elseif ($yesNo) { 'Right' } else { 'Error gone' }
    $rows = for ($i = 0; $i -lt $race.Lanes.Count; $i++) {
        $row = [PSNeuron.Ui.RaceView+Row]@{ Label = $race.Lanes[$i].Label; Left = [double[]]@($race.Lanes[$i].Curve() | ForEach-Object { $_ / $guess }) }
        if ($finished) {
            $r = $results[$i]
            $row.Score = "$([math]::Floor(100 * $(if ($yesNo) { $r.Accuracy } else { $r.Learned }) + 1e-6))%"
            $row.Ready = if ($r.ReadyAt) { "epoch $('{0:N0}' -f $r.ReadyAt)" } else { 'not yet' }
            $row.Worked = "$($r.Worked) of $($r.Starts)"
            $row.Verdict = $r.Verdict
        }
        $row
    }
    $compare.View.SetRows([PSNeuron.Ui.RaceView+Row[]]@($rows), $race.Epochs)
    if ($finished) {
        $compare.Finished = $true
        $app.Compared = $true
        $compare.Results = $results
        $compare.Text.Note = Get-RaceStory $compare.By $results
        $compare.Text.Heading = 'What this shows'
        $compare.Text.Invalidate()
    }
    else { $compare.Text.Heading = "Training $([int](100 * $race.Progress))%"; $compare.Text.Invalidate() }
}

function Start-Race([string]$By) {
    $compare.By = $By
    $compare.Frame = 0
    $compare.Finished = $false
    foreach ($b in $compare.Tabs) { $b.Checked = $b.Tag -eq $By }
    $compare.Text.Note = "Each setting starts five times from different random weights, because one start can be lucky or unlucky. The lines show the middle one. Everything else stays as you set it."
    if ($By -eq 'Activation' -and -not $app.Hidden.Count) {
        $compare.Race = $null
        $compare.View.SetRows([PSNeuron.Ui.RaceView+Row[]]@(), 1)
        $compare.Text.Heading = 'Nothing to compare'
        $compare.Text.Note = 'The activation belongs to hidden neurons, and this network has none. Add a hidden layer first.'
        return
    }
    $compare.Race = New-LessonRace $By
}

function New-CompareWindow {
    $window = [Windows.Forms.Form]@{ Text = "Compare settings: $($app.Lesson.Title)"; BackColor = $theme::Surface; ForeColor = $theme::Text; Font = $theme::Body; ClientSize = [Drawing.Size]::new((Px 820), (Px 640)); StartPosition = 'CenterParent'; AutoScaleMode = 'None'; FormBorderStyle = 'FixedDialog'; MinimizeBox = $false; MaximizeBox = $false; ShowInTaskbar = $false; KeyPreview = $true }
    $window.add_HandleCreated({ $theme::DarkTitleBar($this) })
    $window.add_KeyDown({ if ($_.KeyCode -eq 'Escape') { $this.Close() } })
    $script:compare = @{ Window = $window; Race = $null; Finished = $false; Frame = 0; Results = $null; By = $null; Tabs = @() }
    $x = Px 16
    foreach ($t in @('Activation', 'Activation'), @('LearningRate', 'Learning rate'), @('Size', 'Network size')) {
        $b = New-Button $t[1] { Start-Race $this.Tag } $window -Tab
        $b.Tag = $t[0]
        $b.SetBounds($x, (Px 10), (Px 130), (Px 34)); $x += Px 134
        $compare.Tabs += $b
    }
    $compare.View = [PSNeuron.Ui.RaceView]::new()
    $compare.View.SetBounds(0, (Px 52), (Px 820), (Px 420))
    $compare.Text = [PSNeuron.Ui.NoteCard]@{ TextFont = $theme::Body }
    $compare.Text.SetBounds((Px 16), (Px 478), (Px 788), (Px 148))
    $window.Controls.AddRange(@($compare.View, $compare.Text))
}

function Show-Compare {
    Stop-Training
    if (-not $app.Data) { return }
    New-CompareWindow
    $ticker = [Windows.Forms.Timer]@{ Interval = 30 }
    $ticker.add_Tick({ Update-Race })
    Start-Race $(if ($app.Hidden.Count) { 'Activation' } else { 'LearningRate' })
    $ticker.Start()
    $null = $compare.Window.ShowDialog($form)
    $ticker.Dispose()
    $compare.Window.Dispose()
}
