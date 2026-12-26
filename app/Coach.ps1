# The guide at the bottom of the window: the coach, which comments on the current run,
# and the window that compares settings. The course is in Course.ps1.

$activationNotes = @{
    Sigmoid = 'Squeezes any sum into 0 to 1. That suits a final yes or no. Between layers it learns slowly, because even at its steepest it passes on only a quarter of each correction.'
    tanh    = 'Squeezes any sum into -1 to 1. In the middle it is four times as steep as sigmoid, so corrections get through better and it usually learns faster.'
    ReLU    = 'Says 0 for any sum below zero and passes the rest on unchanged. Simple, quick and common in large networks. A neuron that is always below zero stops learning.'
    'Leaky ReLU' = 'Like ReLU, but a hundredth of a sum below zero still gets through. That keeps a small slope there, so a neuron that says next to nothing can still recover.'
    GELU    = 'Like ReLU with the corner rounded off. Large sums pass, very negative ones turn into almost 0, and in between it dips slightly below zero. Language models such as BERT and GPT-2 use it.'
}

function Get-NeuronSum([int]$Layer, [int]$Index) {
    $size = $app.Values[$Layer - 1].Count
    $sum = $app.Net.GetWeight($Layer - 1, $Index, $size)
    for ($i = 0; $i -lt $size; $i++) { $sum += $app.Net.GetWeight($Layer - 1, $Index, $i) * $app.Values[$Layer - 1][$i] }
    $sum
}

function Update-Curve {
    if ($app.Change) { return }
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
    if ($app.Course -or $app.Change) { return }
    $edge = switch ($Advice.Mood) { 'Good' { $theme::Green } 'Slow' { $theme::Amber } 'Plain' { $theme::Blue } default { $theme::RedText } }
    $title = $Advice.Title; $text = $Advice.Text; $why = $Advice.Why
    $buttons = @(Get-ContinueButton)
    $first = $true
    if ($Advice.State -eq 'New') {
        $title = $app.Lesson.Title
        $text = if ($app.Own) { & $app.Own } else { "$($app.Lesson.Intro)`n$($app.Lesson.Kind)" }
        $guide.Show('What this is', $title, $text, $null, $null, $false, $edge)
    }
    else {
        if ($app.LessonName -eq 'Health' -and $Advice.Mood -eq 'Good' -and (-not $app.Hidden.Count -or ($app.Hidden | Measure-Object -Minimum).Minimum -ge 6)) {
            $text = 'It repeats the readings very well, maybe too well.'
            $why = 'There is no narrow spot in the middle, so it can copy each reading straight across without learning how they belong together. It would copy a fault just as happily.'
        }
        if ($app.LessonName -eq 'Words' -and $Advice.State -notin 'Edited', 'Stopped') { $title, $text, $why, $edge = Get-WordAdvice $Advice $title $text $why $edge }
        $guide.Show('Coach', $title, $text, $why, $null, $false, $edge)
        foreach ($t in $Advice.Try) { $buttons += @{ Text = $t.Label; Click = { param($d) Invoke-Try $d }; Data = $t; Primary = $first }; $first = $false }
        if ($Advice.State -eq 'Memorizing' -and $app.LessonName -eq 'Digits' -and $app.Whole.Count -lt $app.DigitData.Train.Count) { $buttons += @{ Text = 'Learn from 1,500'; Click = { Invoke-LessonButton 'Learn from 1,500'; Start-Training }; Primary = $true } }
    }
    if ($Advice.State -in 'New', 'Edited', 'Stopped') { $buttons += @{ Text = 'Train'; Click = { Start-Training }; Primary = $true } }
    Set-GuideButtons $buttons
}

function Get-EditAdvice($Advice) {
    # The verdict goes by the training so far, which says nothing about what was changed since then.
    $h = $app.Net.LossHistory
    if ($app.Moved -eq 'Stopped') { return Get-StopAdvice $Advice }
    if (-not $app.Moved -or -not $h.Count) { return $Advice }
    $last = $h[$h.Count - 1]
    $loss = $app.Net.Loss($app.Data)
    if ($loss -le $last + 0.1 * $Advice.Checkup.GuessLoss) { return $Advice }
    $title = "It hasn't trained since you changed it"
    $text = "The loss was $(Format-Loss $last) after training. With your change it is $(Format-Loss $loss), so the answers got worse."
    $why = switch ($app.Moved) {
        'Dots' {
            $title = "It hasn't learned from the new dots yet"
            $text = "The loss was $(Format-Loss $last) after training. With the new dots it is $(Format-Loss $loss), because it has never trained on them."
            'Adding an example doesn''t change the network. Only training moves the weights, and with them the border.'
        }
        'Activation' { 'The weights are the same, but they were learned for another curve. Press Train and watch them adapt to this one.' }
        default { 'What it had learned is in the weights, and some of them are different now. Press Train and watch it repair them.' }
    }
    [pscustomobject]@{ State = 'Edited'; Title = $title; Text = $text; Why = $why; Mood = 'Plain'; Try = @(); Learned = $Advice.Learned; Checkup = $Advice.Checkup }
}

function Get-StopAdvice($Advice) {
    # Training ended by itself, and the weights are the ones from its best moment.
    $w = $app.Net.Watch
    $unseen = Format-Share $app.Net.Accuracy($app.Test)
    [pscustomobject]@{
        State = 'Stopped'; Title = 'It stopped by itself'; Mood = 'Good'; Learned = $Advice.Learned; Checkup = $Advice.Checkup
        Text = "The $('{0:N0}' -f $app.Check.Count) examples set aside went best at epoch $('{0:N0}' -f $w.BestEpoch), with a loss of $(Format-Loss $w.Best). $($w.Patience) epochs went by without a better one, so those weights came back. It gets $unseen of the unseen test right."
        Why = 'The practice loss would have kept falling, but from there on the network was mostly learning its examples by heart. Train gives it another try from here.'
        Try = @()
    }
}

function Watch-Unseen {
    # Remembers the best moment on the sentences it doesn't learn from.
    if ($app.LessonName -ne 'Words' -or -not $app.Net.Epoch) { return }
    $app.Unseen = $app.Net.Loss($app.Test)
    if (-not $app.BestUnseen -or $app.Unseen -lt $app.BestUnseen.Loss) { $app.BestUnseen = @{ Loss = $app.Unseen; Epoch = $app.Net.Epoch } }
}

function Get-WordAdvice($Advice, $Title, $Text, $Why, $Edge) {
    # Guessing words needs its own words from the coach, because nobody can get them all right.
    if ($Advice.State -in 'BlewUp', 'AllSilent', 'Stuck', 'TooFast', 'Early' -or $app.Net.Epoch -lt 12) { return $Title, $Text, $Why, $Edge }
    $right = Format-Share $app.Net.Accuracy($app.Test)
    $score = "It gets $right of the next words right in sentences it has never seen."
    if ($app.Net.Epoch -gt $app.BestUnseen.Epoch + 15 -and $app.Unseen -gt 1.06 * $app.BestUnseen.Loss) {
        $Advice.Try = @(@{ Label = 'Start over and stop sooner'; Fresh = $true })
        return 'It has trained for too long', "The loss on its own sentences still falls. On sentences it has never seen, it was lowest around epoch $('{0:N0}' -f $app.BestUnseen.Epoch) and has grown since. $score", 'It is learning its text by heart now, instead of how words follow each other. That is why people keep some text back and stop when the results on it get worse.', $theme::Amber
    }
    if ($app.TextLesson.LookBack -eq 1) {
        $Advice.Try = @(@{ Label = 'Let it look back 3 words'; LookBack = 3 })
        return 'One word is too little to go on', $score, 'After "the" can come "server", "browser", "key" and many more. To know which, it has to see what came before. More training can''t make up for something it isn''t shown.', $theme::Amber
    }
    $Advice.Try = @()
    'It has learned how these sentences go', "$score Press Write on and read what it makes of it.", '100% isn''t possible here: after "the browser checks the", several words are fine. It knows which words tend to follow each other, but not whether a sentence is true.', $theme::Green
}

function Get-ContinueButton { if ($app.Bookmark) { @{ Text = 'Continue course'; Click = { Resume-Course } } } }

function Update-Coach([switch]$Now) {
    if (-not $app.Data) {
        $app.Advice = $null
        if (-not $app.Course) {
            $guide.Show('Coach', 'Nothing to learn from yet', 'Left-click the map for red dots and right-click for blue ones. A network needs examples of both.', $null, $null, $false, $theme::Blue)
            Set-GuideButtons @(Get-ContinueButton)
        }
        return
    }
    $advice = Get-PSNeuronAdvice $app.Net $app.Data -TestData $app.Test
    Watch-Unseen
    $advice = Get-EditAdvice $advice
    # While it trains, a verdict has to hold for two looks in a row, so the words don't flicker.
    if (-not $Now -and $app.Advice -and $advice.State -ne $app.Advice.State -and $advice.State -ne $app.Heard -and $app.Advice.State -ne 'New') { $app.Heard = $advice.State; return }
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
    $app.Change = $null
    if ($Try.LookBack) { Set-LookBack $Try.LookBack }
    if ($Try.LearningRate) { Set-Rate $Try.LearningRate }
    if ($Try.Activation) { Set-Activation $Try.Activation }
    if ($Try.Hidden) { $app.Hidden = @($Try.Hidden) }
    if ($Try.Options) {
        foreach ($k in $Try.Options.Keys) { $app.Options.$k = $Try.Options[$k] }
        $app.Net.UseOptions($app.Options)
        Update-OptionsButton
    }
    if ($Try.Fresh) { Reset-Network } else { $lossView.KeepAsEarlier() }
    Set-Note 'Trying it' "$($Try.Label). $(if ($Try.Fresh) { 'It starts again from new random weights, so the gray line shows the run before.' } else { 'It carries on from where it was.' })"
    Start-Training
}

# ---- comparing settings ----------------------------------------------------

function New-LessonRace([string]$By) {
    if ($By -eq 'Change') {
        # The settings before the latest change against the ones after it.
        $race = [PSNeuron.Race]::new($app.Data, $app.Lesson.RaceEpochs)
        foreach ($lane in @('before', $app.Change.Before), @('with your change', (Get-Setup))) {
            $s = $lane[1]
            $p = @{ Inputs = $app.Data.InputCount; Outputs = $app.Data.OutputCount; Activation = $s.Activation; OutputActivation = $app.Lesson.Output; LearningRate = $s.Rate }
            if ($s.Hidden.Count) { $p.Hidden = [int[]]$s.Hidden }
            $all = foreach ($seed in 1..5) { $n = New-PSNeuronNetwork @p -Seed $seed; $n.UseOptions($s.Options); $n.Reset($seed); $n }
            $race.Lanes.Add([PSNeuron.Lane]@{ Label = $lane[0]; Networks = [PSNeuron.FastNetwork[]]@($all) })
        }
        return $race
    }
    $p = @{ Data = $app.Data; By = $By; Hidden = [int[]]$app.Hidden; Activation = $cmbActivation.SelectedItem; OutputActivation = $app.Lesson.Output; LearningRate = $(if ($By -eq 'Method') { (Get-Setup).PlainRate } else { $sldRate.Value }); Epochs = $app.Lesson.RaceEpochs; Options = $app.Options }
    if ($By -eq 'Size') { $p.Sizes = $app.Lesson.Sizes }
    New-PSNeuronRace @p
}

function Format-Epochs([int]$Count) { "$('{0:N0}' -f $Count) epoch$(if ($Count -ne 1) { 's' })" }

function Get-RaceStory([string]$By, [object[]]$Results) {
    # First what happened here, from the results. Then why, which holds in general.
    if ($By -eq 'Change') {
        $a = $Results[0]; $b = $Results[1]
        $story = if ($a.ReadyAt -and $b.ReadyAt) {
            $words = if ($b.ReadyAt -lt $a.ReadyAt / 1.3) { 'Your change helped here: it got there sooner' } elseif ($b.ReadyAt -gt $a.ReadyAt * 1.3) { 'Your change slowed it down here: it got there later' } else { 'Your change made little difference to the speed' }
            "$words, after $(Format-Epochs $b.ReadyAt), against $('{0:N0}' -f $a.ReadyAt) before."
        }
        elseif ($b.ReadyAt) { "Your change made the difference: it got there after $(Format-Epochs $b.ReadyAt), and the old settings didn't in this time." }
        elseif ($a.ReadyAt) { "Your change hurt here: it didn't get there in this time, and the old settings did after $(Format-Epochs $a.ReadyAt)." }
        else { "Neither got there in this time. The old settings removed $(Format-Share $a.Learned) of the error, and yours $(Format-Share $b.Learned)." }
        return "$story It worked from $($b.Worked) of 5 random starts, against $($a.Worked) before.`n`nWhy: $($app.Change.Why)"
    }
    $best = @($Results | Where-Object { $_.ReadyAt -and $_.Worked * 2 -gt $_.Starts } | Sort-Object ReadyAt)
    $failed = @($Results | Where-Object { -not $_.ReadyAt })
    $story = if (-not $best.Count) { 'None of these got there in the time given. ' }
    elseif ($best.Count -gt 1 -and $best[1].ReadyAt -le $best[0].ReadyAt * 1.3) { "$($best[0].Label) and $($best[1].Label) were about equally quick here. " }
    else { "$($best[0].Label) got there first here, after $(Format-Epochs $best[0].ReadyAt). " }
    if ($failed.Count -and $best.Count) { $story += "$(Join-Words @($failed | ForEach-Object Label)) didn't get there in time. " }
    $risky = @($Results | Where-Object { $_.ReadyAt -and $_.Worked -lt $_.Starts })
    if ($risky.Count) {
        $least = ($risky | Measure-Object Worked -Minimum).Minimum
        $same = @($risky | Where-Object Worked -EQ $least)
        $story += "$(Join-Words @($same | ForEach-Object Label)) worked from only $least of $($same[0].Starts) random starts, so $(if ($same.Count -eq 1) { 'it depends' } else { 'they depend' }) on luck. "
    }
    $why = switch ($By) {
        'Activation' { 'Sigmoid passes on at most a quarter of each correction, and that shrinks with every layer. The others can pass on all of it, so they usually learn sooner. ReLU neurons can fall silent for good, which is why it sometimes depends on the start. Leaky ReLU and GELU were made so that a neuron keeps some slope below zero, which gives it a chance to recover.' }
        'Method' { 'Plain steps follow only the latest mistake. Momentum keeps part of its speed, so steps that agree add up. Adam gives every weight a step size of its own. Each got a learning rate that suits it, because the same rate would make momentum and Adam take much bigger steps. None of them is always the best.' }
        'LearningRate' { 'The learning rate is the size of each step. Small steps are safe but slow. Bigger ones are faster until they start stepping over the answer. The right size depends on the problem, so people try a few, as you just did.' }
        'Size' {
            if ($app.LessonName -eq 'Health') { 'The middle layer is a narrow gate. With one neuron there, too little gets through to rebuild six readings. The sample was made from two hidden causes, how busy the server is and how much disk it uses, so two neurons are enough.' }
            elseif ($app.LessonName -in 'Fault', 'Words') { 'Two neurons are a narrow gate: everything has to squeeze through two numbers, and too much gets lost. Without a hidden layer there is no gate, and every word simply votes for the answers it goes with. That already works well here. Look at the unseen score too, not only at the speed.' }
            elseif ($best.Count -and $best[0].Label -eq 'no hidden layer') { 'Bigger is not always better. This problem can be solved by adding up the inputs with the right weights, so hidden layers add work and gain little.' }
            else { 'Each hidden neuron adds a bend to what the network can draw. Too few can''t make the shape, however long you train. Extra ones cost time and make it easier to memorize, so aim for just enough.' }
        }
    }
    # Sentences can start with a label such as "rate 0.1".
    $story = [regex]::Replace($story, '(^|\. )([a-z])', { param($m) $m.Value.ToUpper() })
    "$story`n`nWhy: $why"
}

function Get-LaneSetup($Lane) {
    $n = $Lane.Networks[0]; $sizes = $n.GetSizes()
    @{ Options = $n.GetOptions(); StopAfter = $app.StopAfter; PlainRate = $(if ($n.GetOptions().Method -eq 'Plain') { [math]::Round([double]$n.LearningRate, 5) } else { (Get-Setup).PlainRate }); Hidden = @(if ($sizes.Count -gt 2) { $sizes[1..($sizes.Count - 2)] }); Activation = $n.Activation; Rate = [math]::Round([double]$n.LearningRate, 5) }
}

function Update-Race {
    if ($compare.By -eq 'Others') { Update-Methods; return }
    $race = $compare.Race
    if (-not $race -or $compare.Finished) { return }
    $finished = $race.Run(30)
    $compare.Frame++
    if (-not $finished -and $compare.Frame % 4) { return }
    $guess = [PSNeuron.Checkup]::new($race.Lanes[0].Networks[0], $race.Data, 2000).GuessLoss
    $results = if ($finished) { @(Get-PSNeuronRaceResult $race -TestData $app.Test -Goal ($app.Lesson.Goal ?? 0.9)) }
    $yesNo = $app.Lesson.Score
    $compare.View.GoalTitle = "$(Format-Share ($app.Lesson.Goal ?? 0.9)) less error by"
    $compare.View.ScoreTitle = if ($app.Test) { 'Unseen right' } elseif ($yesNo) { 'Right' } else { 'Error gone' }
    $rows = for ($i = 0; $i -lt $race.Lanes.Count; $i++) {
        $row = [PSNeuron.Ui.RaceView+Row]@{ Label = "$($race.Lanes[$i].Label)$(if ($i -eq $compare.Current) { ' (now)' })"; Left = [double[]]@($race.Lanes[$i].Curve() | ForEach-Object { $_ / $guess }) }
        if ($finished) {
            $r = $results[$i]
            $row.Score = Format-Share $(if ($yesNo) { $r.Accuracy } else { $r.Learned })
            $row.Ready = if ($r.ReadyAt) { "epoch $('{0:N0}' -f $r.ReadyAt)" } else { 'not yet' }
            $row.Worked = "$($r.Worked) of $($r.Starts)"
            $row.Verdict = $r.Verdict
        }
        $row
    }
    $compare.View.SetRows([PSNeuron.Ui.RaceView+Row[]]@($rows), $race.Epochs)
    if ($finished) {
        $compare.Finished = $true
        $app.Compared = $compare.By
        $compare.Results = $results
        $compare.Text.Note = Get-RaceStory $compare.By $results
        $compare.Text.Heading = 'What this shows'
        # The quickest one that isn't in use yet can be taken over with one click.
        $best = 0..($results.Count - 1) | Where-Object { $results[$_].ReadyAt -and $results[$_].Worked * 2 -gt $results[$_].Starts } | Sort-Object { $results[$_].ReadyAt } | Select-Object -First 1
        if ($null -ne $best) {
            $setup = Get-LaneSetup $race.Lanes[$best]
            if (-not (Test-SameSetup $setup (Get-Setup))) {
                $compare.Use.Tag = @{ Setup = $setup; Label = $results[$best].Label }
                $compare.Use.Text = if ($compare.By -eq 'Change') { 'Go back to before' } else { "Use $($results[$best].Label)" }
                $compare.Use.Visible = $true
            }
        }
        $compare.Text.Invalidate()
    }
    else { $compare.Text.Heading = "Training $([int](100 * $race.Progress))%"; $compare.Text.Invalidate() }
}

function Start-Race([string]$By) {
    $compare.By = $By
    $compare.Frame = 0
    $compare.Finished = $false
    $compare.Use.Visible = $false
    foreach ($b in $compare.Tabs) { $b.Checked = $b.Tag -eq $By }
    $others = $By -eq 'Others'
    $compare.Methods.Visible = $others; $compare.Detail.Visible = $others
    $compare.View.Visible = -not $others
    if ($others) { $compare.Text.SetBounds((Px 16), (Px 376), (Px 928), (Px 106)); Start-Methods; return }
    $compare.Text.SetBounds((Px 16), (Px 478), (Px 928), (Px 148))
    $compare.Text.Note = "Each setting starts five times from different random weights, because one start can be lucky or unlucky. The lines show the middle one. Everything else stays as you set it.$(if ($app.StopAfter) { ' Here all of them train for the same time, so stopping early is left out.' })"
    if ($By -eq 'Activation' -and -not $app.Hidden.Count) {
        $compare.Race = $null
        $compare.View.SetRows([PSNeuron.Ui.RaceView+Row[]]@(), 1)
        $compare.Text.Heading = 'Nothing to compare'
        $compare.Text.Note = 'The activation belongs to hidden neurons, and this network has none. Add a hidden layer first.'
        return
    }
    $compare.Race = New-LessonRace $By
    # The settings in use are marked, except where the labels already say it.
    $compare.Current = -1
    if ($By -ne 'Change') {
        $mine = Get-Setup
        for ($i = 0; $i -lt $compare.Race.Lanes.Count; $i++) { if (Test-SameSetup $mine (Get-LaneSetup $compare.Race.Lanes[$i])) { $compare.Current = $i } }
    }
}

function New-CompareWindow {
    $window = [Windows.Forms.Form]@{ Text = "Compare settings: $($app.Lesson.Title)"; BackColor = $theme::Surface; ForeColor = $theme::Text; Font = $theme::Body; ClientSize = [Drawing.Size]::new((Px 960), (Px 640)); StartPosition = 'CenterParent'; AutoScaleMode = 'None'; FormBorderStyle = 'FixedDialog'; MinimizeBox = $false; MaximizeBox = $false; ShowInTaskbar = $false; KeyPreview = $true; Icon = $form.Icon }
    $window.add_HandleCreated({ $theme::DarkTitleBar($this) })
    $window.add_KeyDown({ if ($_.KeyCode -eq 'Escape') { $this.Close() } })
    $script:compare = @{ Window = $window; Race = $null; Finished = $false; Frame = 0; Results = $null; By = $null; Tabs = @(); Use = $null; Chosen = $null; Current = -1 }
    $x = Px 16
    foreach ($t in @(if ($app.Change) { , @('Change', 'Your change') }) + @(, @('Activation', 'Activation')) + @(, @('LearningRate', 'Learning rate')) + @(, @('Size', 'Network size')) + @(, @('Method', 'Learning method')) + @(, @('Others', 'Other methods'))) {
        $b = New-Button $t[1] { Start-Race $this.Tag } $window -Tab
        $b.Tag = $t[0]
        $width = [Windows.Forms.TextRenderer]::MeasureText($t[1], $theme::Body).Width + (Px 20)
        $b.SetBounds($x, (Px 10), $width, (Px 34)); $x += $width + (Px 2)
        $compare.Tabs += $b
    }
    $compare.Use = New-Button 'Use this' { $compare.Chosen = $this.Tag; $compare.Window.Close() } $window -Primary
    $compare.Use.SetBounds((Px 724), (Px 11), (Px 220), (Px 32))
    $compare.Use.Visible = $false
    $compare.View = [PSNeuron.Ui.RaceView]::new()
    $compare.View.SetBounds(0, (Px 52), (Px 960), (Px 420))
    $compare.Methods = [PSNeuron.Ui.MethodView]@{ Visible = $false }
    $compare.Methods.SetBounds(0, (Px 52), (Px 960), (Px 318))
    $compare.Methods.add_Picked({ param($i) Show-Method $i })
    $compare.Text = [PSNeuron.Ui.NoteCard]@{ TextFont = $theme::Body }
    $compare.Text.SetBounds((Px 16), (Px 478), (Px 928), (Px 148))
    $compare.Detail = [PSNeuron.Ui.NoteCard]@{ TextFont = $theme::Body; Edge = $theme::Amber; Visible = $false }
    $compare.Detail.SetBounds((Px 16), (Px 490), (Px 928), (Px 138))
    $window.Controls.AddRange(@($compare.View, $compare.Methods, $compare.Text, $compare.Detail))
}

function Use-Choice($Choice) {
    # Takes over the winner of a comparison, with fresh weights as in the comparison.
    $before = Get-Setup
    Use-Setup $Choice.Setup
    Show-Change Compare $before "You are now using $($Choice.Label)" "It got there first in the comparison. The network starts again from new random weights: $(Format-Layers $app.Hidden), $($app.Net.Activation), learning rate $($Choice.Setup.Rate)$(if ($on = Format-Options $app.Options 0) { ", $on" })." 'The winner on this problem may lose on another one. That is why people compare instead of trusting a rule.'
}

function Show-Compare([string]$By) {
    Stop-Training
    if (-not $app.Data) { Set-Note 'Nothing to compare yet' 'Add some red and blue dots first.'; return }
    New-CompareWindow
    $ticker = [Windows.Forms.Timer]@{ Interval = 30 }
    $ticker.add_Tick({ Update-Race })
    Start-Race $(if ($By) { $By } elseif ($app.Hidden.Count) { 'Activation' } else { 'LearningRate' })
    $ticker.Start()
    $null = $compare.Window.ShowDialog($form)
    $ticker.Dispose()
    $compare.Window.Dispose()
    if ($compare.Chosen) { if ($compare.By -eq 'Change') { Undo-Change } else { Use-Choice $compare.Chosen } }
}
