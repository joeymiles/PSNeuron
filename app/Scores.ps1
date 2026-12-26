# The score card: not only how many answers are right, but which ones get mixed up.

function Get-AnswerNames {
    switch ($app.LessonName) {
        'Neuron' { 'fine', 'needs attention' }
        'XOR' { '0', '1' }
        'Dots' { 'blue', 'red' }
        'Health' { 'healthy', 'fault' }
        default { $app.Lesson.OutputNames }
    }
}

function Get-FaultTest {
    # The lesson itself has no marked faults, so the score card brings its own readings.
    if (-not $scoreWindow.Faults) {
        $t = New-PSNeuronFaultTest
        $scoreWindow.Faults = @{ IsFault = $t.IsFault; Surprise = [double[]]@(foreach ($r in $t.Readings) { Get-PSNeuronSurprise $app.Net $r }) }
    }
    $scoreWindow.Faults
}

function Get-ScoreCard {
    $s = $scoreWindow
    if ($app.LessonName -eq 'Health') {
        $t = Get-FaultTest
        $limit = $app.HealthLimit * $s.Limit.Value
        return [PSNeuron.ScoreCard]::new($t.IsFault, [int[]]@(foreach ($v in $t.Surprise) { [int]($v -gt $limit) }), 2)
    }
    [PSNeuron.ScoreCard]::Of($app.Net, $(if ($s.Unseen) { $app.Test } else { $app.Data }), $(if ($s.HasLimit) { $s.Limit.Value } else { 0.5 }))
}

function Format-Score($Value) { if ($null -eq $Value) { 'none' } else { Format-Share $Value } }

function Get-ScoreStory($Card, [object[]]$Rows, [string[]]$Names) {
    $s = $scoreWindow
    $right = Format-Share $Card.Accuracy; $lazy = Format-Share $Card.AlwaysTheSame
    if ($app.LessonName -eq 'Health') {
        $f = $Rows[1]; $found = $Card.Counts[1][1]; $alarms = $Card.Counts[0][1]
        $text = "Of $('{0:N0}' -f $Card.Rows) made-up readings, $($f.Rows) have a fault. Calling everything healthy would be right $lazy of the time and find none of them, so ""$right right"" says little here. "
        $text += "At this limit it finds $found of the $($f.Rows) faults$(if ($alarms) { " and raises $alarms false alarm$(if ($alarms -ne 1) { 's' })" } else { ', with no false alarms' })."
        return "$text`n`nDrag the alarm limit. A lower one finds more faults but cries wolf more often, and a higher one does the opposite. Which mistake is worse is not for the network to decide. That is up to you."
    }
    $first = if (-not $app.Net.Epoch -and -not $app.Touched) { "It hasn't been trained yet, so these are the scores of random weights. " } else { '' }
    $text = "${first}It gets $right of $('{0:N0}' -f $Card.Rows) $(if ($s.Unseen) { 'unseen' } else { 'practice' }) examples right. Always giving the most common answer would get $lazy."
    if ($app.LessonName -eq 'Words') { return "$text With $($Names.Count) possible words, a table of all mix-ups would be too big.`n`nA word like ""the"" fits in many places, so it is easy to say too often. That gives it a good recall and a poorer precision. 100% isn't possible, because several words can be fine at the same place." }
    $worst = $Card.WorstMixUp()
    if ($worst) { $text += " Its most common mistake: $($worst[2]) time$(if ($worst[2] -ne 1) { 's' }) it said ""$($Names[$worst[1]])"" and the right answer was ""$($Names[$worst[0]])""." }
    $weak = $s.Weakest
    if ($weak) {
        $text += "`n`nIts weakest answer is ""$($weak.Answer)"". "
        $text += if ($null -eq $weak.Precision) { "It never gives it, so it finds none of the $($weak.Rows)." } else { "When it says so, it is right $(Format-Share $weak.Precision) of the time (precision), and it finds $(Format-Share $weak.Recall) of all $($weak.Rows) (recall)." }
    }
    elseif (-not $worst) { $text += "`n`nNo mistakes at all, so every score is 100%. $(if ($s.Unseen) { 'It had never seen these examples.' } else { 'It learned from these very examples, so that says little about new ones.' })" }
    if ($s.HasLimit) { $text += if ($weak) { ' Drag the limit to trade one for the other.' } else { ' Drag the limit to see which mistakes come first.' } }
    $text
}

function Update-ScoreWindow {
    $s = $scoreWindow
    foreach ($b in $s.Tabs) { $b.Checked = $b.Tag -eq $s.Unseen }
    if ($app.LessonName -eq 'Health' -and -not $app.HealthLimit) {
        $s.View.SetCard($null, [PSNeuron.Ui.ScoreView+Row[]]@())
        $s.Limit.Visible = $false
        $s.Card.Heading = 'Nothing to score yet'
        $s.Card.Note = 'It has to learn what normal looks like before it can raise an alarm. Close this, press Train for at least 10 epochs, and open it again.'
        return
    }
    $names = @(Get-AnswerNames)
    $card = Get-ScoreCard
    $rows = @(Get-PSNeuronScore -Card $card -Names $names)
    $s.Result = $card
    $s.Weakest = $rows | Where-Object { $_.Rows -and $_.F1 -lt 1 } | Sort-Object F1 | Select-Object -First 1
    $many = $names.Count -gt 12
    $shown = if ($many) { @($rows | Sort-Object Rows -Descending | Select-Object -First 10) } else { $rows }
    $s.View.Instead = 'The ten most common words'
    $s.View.SetCard($(if (-not $many) { $card.Counts }), [PSNeuron.Ui.ScoreView+Row[]]@(foreach ($r in $shown) {
                [PSNeuron.Ui.ScoreView+Row]@{ Name = $r.Answer; Rows = '{0:N0}' -f $r.Rows; Precision = Format-Score $r.Precision; Recall = Format-Score $r.Recall; F1 = Format-Score $r.F1; Weakest = -not $many -and $r -eq $s.Weakest }
            }))
    $s.Card.Heading = "$(Format-Share $card.Accuracy) right, but which ones?"
    if ($card.Accuracy -eq 1) { $s.Card.Heading = 'Everything right' }
    $s.Card.Note = Get-ScoreStory $card $rows $names
}

function New-ScoreWindow {
    $window = [Windows.Forms.Form]@{ Text = "Score card: $($app.Lesson.Title)"; BackColor = $theme::Surface; ForeColor = $theme::Text; Font = $theme::Body; ClientSize = [Drawing.Size]::new((Px 960), (Px 640)); StartPosition = 'CenterParent'; AutoScaleMode = 'None'; FormBorderStyle = 'FixedDialog'; MinimizeBox = $false; MaximizeBox = $false; ShowInTaskbar = $false; KeyPreview = $true; Icon = $form.Icon }
    $window.add_HandleCreated({ $theme::DarkTitleBar($this) })
    $window.add_KeyDown({ if ($_.KeyCode -eq 'Escape') { $this.Close() } })
    $script:scoreWindow = @{ Window = $window; Unseen = [bool]$app.Test; Tabs = @(); Faults = $null; Weakest = $null; Result = $null }
    $s = $scoreWindow
    if ($app.LessonName -eq 'Health') { Update-LessonView -Full }
    $x = Px 16
    foreach ($t in $(if ($app.Test) { , @('Unseen examples', $true) }), $(if ($app.LessonName -ne 'Health') { , @('Practice examples', $false) } else { , @('1,000 marked readings', $false) })) {
        if (-not $t) { continue }
        $b = New-Button $t[0] { $scoreWindow.Unseen = $this.Tag; Update-ScoreWindow } $window -Tab
        $b.Tag = $t[1]
        $width = [Windows.Forms.TextRenderer]::MeasureText($t[0], $theme::Body).Width + (Px 26)
        $b.SetBounds($x, (Px 10), $width, (Px 34)); $x += $width + (Px 4)
        $s.Tabs += $b
    }
    $health = $app.LessonName -eq 'Health'
    $s.HasLimit = $health -or $app.Net.GetSizes()[-1] -eq 1
    $s.Limit = [PSNeuron.Ui.Slider]@{
        Caption = $(if ($health) { 'Alarm limit (1 is the one in the lesson)' } else { "Says ""$((Get-AnswerNames)[1])"" from" }); Format = '0.0#'; Value = $(if ($health) { 1 } else { 0.5 })
        Steps = $(if ($health) { [double[]](0.2, 0.4, 0.6, 0.8, 1, 1.5, 2, 2.5, 3, 4, 5) } else { [double[]](0.05, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 0.95) })
        AccessibleName = 'Limit'; Visible = $s.HasLimit
    }
    $s.Limit.SetBounds((Px 624), (Px 8), (Px 320), (Px 38))
    $s.Limit.add_ValueChanged({ $app.Seen.Limit = $true; Update-ScoreWindow })
    $s.View = [PSNeuron.Ui.ScoreView]::new()
    $s.View.SetBounds(0, (Px 54), (Px 960), (Px 400))
    $s.Legend = New-Label 'Precision: when it gives this answer, how often is it right?   Recall: of all that really are this, how many does it find?   F1: both in one number. It is only high when both are.' $window $theme::Small $theme::Text2
    $s.Legend.SetBounds((Px 16), (Px 456), (Px 928), (Px 36))
    $s.Card = [PSNeuron.Ui.NoteCard]@{ TextFont = $theme::Body }
    $s.Card.SetBounds((Px 16), (Px 496), (Px 928), (Px 130))
    $window.Controls.AddRange(@($s.Limit, $s.View, $s.Card))
    Update-ScoreWindow
}

function Show-Scores {
    Stop-Training
    if (-not $app.Data) { Set-Note 'Nothing to score yet' 'Add some red and blue dots first.'; return }
    $form.Cursor = 'WaitCursor'
    New-ScoreWindow
    $form.Cursor = 'Default'
    $null = $scoreWindow.Window.ShowDialog($form)
    $app.Scored = $true
    $scoreWindow.Window.Dispose()
}
