# The window behind "More options": how the network takes its steps, how it starts, and what keeps
# it from memorizing. Everything is off until someone picks it.

$optionRows = @(
    @{ Key = 'Method'; Name = 'Learning method'; Group = 'HOW IT LEARNS'; Usual = 'Plain'; Choices = @(
            @{ Value = 'Plain'; Label = 'Plain steps'; Title = 'Plain steps'
                Text = 'Every correction moves the weights straight against the latest mistake, and is then forgotten. This is plain gradient descent, and the easiest to understand.' }
            @{ Value = 'Momentum'; Label = 'Momentum'; Title = 'Momentum'; Short = 'momentum'
                Text = 'Like a ball rolling downhill, each step keeps 90% of the speed of the one before. Steps that agree add up, and steps that point back and forth cancel out.'
                Why = 'When all steps agree, they grow to ten times the size, so momentum needs a lower learning rate.' }
            @{ Value = 'Adam'; Label = 'Adam'; Title = 'Adam'; Short = 'Adam'
                Text = 'Adam gives every weight a step size of its own. It looks at how large that weight''s corrections usually are and evens them out, so weights that get tiny corrections move too. It also uses momentum.'
                Why = 'Each weight moves by about the learning rate itself, so Adam needs a much lower one.' }
        )
    }
    @{ Key = 'BatchSize'; Name = 'Examples per step'; Usual = 1; Choices = @(
            @{ Value = 1; Label = '1'; Title = 'A step after every example'
                Text = 'The weights move after each single example. That gives many small, slightly wobbly steps in every epoch.' }
            @{ Value = 8; Label = '8'; Title = 'A step for every 8 examples'; Short = '8 examples per step'
                Text = 'The network looks at 8 examples, takes the average of their corrections, and moves the weights once. Such a group is called a mini-batch.'
                Why = 'The average is steadier than one example, but there are fewer steps in each epoch. At the same learning rate it needs more epochs.' }
            @{ Value = 32; Label = '32'; Title = 'A step for every 32 examples'; Short = '32 examples per step'
                Text = 'The network takes the average correction of 32 examples and moves the weights once. Such a group is called a mini-batch.'
                Why = 'Large networks are trained with groups like this because graphics cards can work on many examples at once. Here it mostly means fewer steps, so it needs more epochs or a higher learning rate.' }
            @{ Value = 0; Label = 'All'; Title = 'One step for each epoch'; Short = 'all examples in one step'
                Text = 'The network looks at every example before it moves the weights a single time.'
                Why = 'That is the steadiest direction there is, but one step for each epoch is very few. Expect it to be slow.' }
        )
    }
    @{ Key = 'Schedule'; Name = 'Learning rate over time'; Usual = 'Steady'; Choices = @(
            @{ Value = 'Steady'; Label = 'Steady'; Title = 'A steady learning rate'
                Text = 'The steps keep the size you set with the slider for as long as you train.' }
            @{ Value = 'Cosine'; Label = 'Slow down'; Title = 'Big steps first, small ones later'; Short = 'a learning rate that slows down'
                Text = { "Over the next $('{0:N0}' -f $app.Lesson.RaceEpochs) epochs the learning rate falls along a smooth curve to a hundredth of what you set. After that it stays there. This is called cosine decay." }
                Why = 'Big steps cover ground early, and small ones settle at the end. It helps most when the rate is a bit too high. If the rate was right already, it can run out of steps too soon.' }
            @{ Value = 'Warmup'; Label = 'Warm up first'; Title = 'Warm up, then slow down'; Short = 'a warm-up'
                Text = { "The learning rate climbs during the first $('{0:N0}' -f [math]::Ceiling($app.Lesson.RaceEpochs / 10)) epochs. Then it falls to a hundredth of what you set by epoch $('{0:N0}' -f $app.Lesson.RaceEpochs), and stays there." }
                Why = 'At the start the weights are random, so big steps can do harm. Large networks are often trained this way. In one this small, the warm-up rarely makes a difference.' }
        )
    }
    @{ Key = 'ClipAt'; Name = 'Limit big corrections'; Usual = 0; Choices = @(
            @{ Value = 0; Label = 'Off'; Title = 'No limit'; Text = 'Every correction counts in full, however large it is.' }
            @{ Value = 5; Label = 'At 5'; Title = 'Corrections of at most 5'; Short = 'corrections limited to 5'
                Text = 'If the correction for all weights together gets longer than 5, it is shortened to 5. Its direction stays the same. This is called gradient clipping.'
                Why = 'Now and then one example asks for a huge correction, and that can throw away what was learned. When corrections keep growing like that, people speak of exploding gradients.' }
            @{ Value = 1; Label = 'At 1'; Title = 'Corrections of at most 1'; Short = 'corrections limited to 1'
                Text = 'If the correction for all weights together gets longer than 1, it is shortened to 1. Its direction stays the same. This is called gradient clipping.'
                Why = 'It is a safety belt against exploding gradients. In a calm run it changes little. Try it with a learning rate that is a bit too high.' }
        )
    }
    @{ Key = 'Start'; Name = 'Starting weights'; Usual = 'Xavier'; Choices = @(
            @{ Value = 'Xavier'; Label = 'Balanced'; Title = 'Balanced random weights'
                Text = 'Random numbers, in a range that fits the number of neurons on both sides. That keeps the signals from fading or growing on their way through the layers. It is known as Xavier or Glorot initialization.' }
            @{ Value = 'He'; Label = 'Made for ReLU'; Title = 'Starting weights made for ReLU'; Short = 'starting weights made for ReLU'
                Text = 'The hidden layers get a range that depends only on how many inputs a neuron has, and is wider. It is known as He initialization, after Kaiming He. The network starts over with new weights.'
                Why = 'ReLU turns about half of its sums into 0, and the wider range makes up for that. With tanh or Sigmoid it has no such reason.' }
            @{ Value = 'Zero'; Label = 'All zero'; Title = 'All weights at zero'; Short = 'all weights starting at 0'
                Text = 'This one is meant to fail. Every hidden neuron starts the same and gets the same correction, so they stay copies of each other. The network starts over.'
                Why = 'It shows why the start has to be random: only neurons that differ can learn different things.' }
        )
    }
    @{ Key = 'WeightDecay'; Name = 'Weight decay'; Group = 'AGAINST MEMORIZING'; Usual = 0; Choices = @(
            @{ Value = 0; Label = 'Off'; Title = 'No weight decay'; Text = 'Weights grow as large as training makes them.' }
            @{ Value = 0.0001; Label = '0.0001'; Title = 'A very gentle pull towards zero'; Short = 'weight decay 0.0001'
                Text = 'Every step also shrinks each weight by a tiny share, so only weights that keep earning their place stay large. Biases are left alone.'
                Why = 'Large weights allow sharp bends that fit single examples. In a network this small, 0.0001 does next to nothing.' }
            @{ Value = 0.001; Label = '0.001'; Title = 'A gentle pull towards zero'; Short = 'weight decay 0.001'
                Text = 'Every step also shrinks each weight by a small share, so only weights that keep earning their place stay large. Biases are left alone.'
                Why = 'Large weights allow sharp bends that fit single examples. Smaller ones give smoother answers.' }
            @{ Value = 0.01; Label = '0.01'; Title = 'A firm pull towards zero'; Short = 'weight decay 0.01'
                Text = 'Every step also shrinks each weight by a share you can notice, so only weights that keep earning their place stay large. Biases are left alone.'
                Why = 'Large weights allow sharp bends that fit single examples. With too much decay, the network can''t learn what it should either. That is underfitting.' }
        )
    }
    @{ Key = 'Dropout'; Name = 'Dropout'; Usual = 0; Choices = @(
            @{ Value = 0; Label = 'Off'; Title = 'No dropout'; Text = 'All hidden neurons take part in every example.' }
            @{ Value = 0.1; Label = '10%'; Title = 'Send 10% of the hidden neurons away'; Short = 'dropout 10%' }
            @{ Value = 0.25; Label = '25%'; Title = 'Send 25% of the hidden neurons away'; Short = 'dropout 25%' }
            @{ Value = 0.5; Label = '50%'; Title = 'Send half of the hidden neurons away'; Short = 'dropout 50%' }
        )
        Text = 'For every practice example, a different random part of the hidden neurons sits out. The others are made louder to stand in for them. When the network is tested or used, all of them take part.'
        Why = 'No neuron can rely on one certain partner, so it is harder to learn examples by heart. It was made for large networks. In small ones like these it often costs more than it brings.'
    }
    @{ Key = 'StopAfter'; Name = 'Stop early'; Usual = 0; Choices = @(
            @{ Value = 0; Label = 'Off'; Title = 'Train until you stop it'; Text = 'Training goes on until you press Stop.' }
            @{ Value = 10; Label = 'After 10'; Title = 'Stop after 10 epochs without progress'; Short = 'stopping early after 10 epochs' }
            @{ Value = 30; Label = 'After 30'; Title = 'Stop after 30 epochs without progress'; Short = 'stopping early after 30 epochs' }
        )
        Text = 'One in five practice examples is set aside, and the network never learns from them. When it stops getting better on those, training ends and the best weights come back. The network starts over.'
        Why = 'The practice loss keeps falling while a network memorizes. The loss on examples it hasn''t learned from shows when that begins.'
    }
)

# ---- what is on ------------------------------------------------------------

function Get-OptionValue($Options, [int]$StopAfter, [string]$Key) {
    # Decimals are kept as short numbers, so they are rounded to compare them with the ones on the buttons.
    if ($Key -eq 'StopAfter') { return $StopAfter }
    $v = $Options.$Key
    if ($v -is [float]) { [math]::Round([double]$v, 6) } else { $v }
}

function Get-ActiveChoices($Options, [int]$StopAfter) {
    # The choices that differ from the usual, each with its row.
    foreach ($row in $optionRows) {
        $v = Get-OptionValue $Options $StopAfter $row.Key
        if ($v -eq $row.Usual) { continue }
        $choice = $row.Choices | Where-Object { $_.Value -eq $v } | Select-Object -First 1
        if ($choice) { @{ Row = $row; Choice = $choice } }
    }
}

function Format-Options($Options, [int]$StopAfter) { Join-Words @(Get-ActiveChoices $Options $StopAfter | ForEach-Object { $_.Choice.Short }) }
function Join-Words([string[]]$Words) { if ($Words.Count -lt 2) { "$Words" } else { "$(($Words | Select-Object -SkipLast 1) -join ', ') and $($Words[-1])" } }
function Get-ChoiceText($Row, $Choice, [string]$Part) { $t = $Choice[$Part] ?? $Row[$Part]; if ($t -is [scriptblock]) { & $t } else { $t } }

function Test-OptionsOn { $app.StopAfter -or @(Get-ActiveChoices $app.Options 0).Count }

function Update-OptionsButton {
    $on = @(Get-ActiveChoices $app.Options $app.StopAfter).Count
    $btnOptions.Text = if ($on) { "More options ($on)" } else { 'More options' }
    $btnOptions.Checked = [bool]$on
}

function Clear-Options {
    # Back to the usual settings, without starting over. The caller does that.
    $app.Options = [PSNeuron.TrainingOptions]@{ ScheduleEpochs = $app.Lesson.RaceEpochs }
    $app.PlainRate = $app.Lesson.LearningRate
    if ($app.StopAfter) { $app.StopAfter = 0; if ($app.Whole) { Set-Practice $app.Whole } }
    Update-OptionsButton
}

function Set-Practice($Data) {
    # Stopping early needs examples that the network doesn't learn from. The unseen test must not be
    # used for it, or it would no longer be a fair test.
    $app.Whole = $Data
    $app.Order = $null
    if (-not $app.StopAfter) { $app.Data = $Data; $app.Check = $null; return }
    $random = [Random]::new(7)
    $keep = [Collections.Generic.List[int]]::new(); $aside = [Collections.Generic.List[int]]::new()
    if ($app.LessonName -eq 'Words') {
        # Whole sentences go aside, because the words of one sentence give each other away.
        $sentence = -1; $before = [int]::MaxValue
        for ($i = 0; $i -lt $Data.Count; $i++) {
            $length = $app.TextLesson.Starts[$i].Length
            if ($length -le $before) { $sentence++ }
            $before = $length
            if ($sentence % 5 -eq 4) { $aside.Add($i) } else { $keep.Add($i) }
        }
    }
    else {
        $mixed = 0..($Data.Count - 1) | Sort-Object { $random.Next() }
        $many = [math]::Max(1, [int][math]::Round($Data.Count / 5))
        $aside.AddRange([int[]]@($mixed | Select-Object -First $many)); $keep.AddRange([int[]]@($mixed | Select-Object -Skip $many | Sort-Object))
    }
    $app.Data = [PSNeuron.Dataset]::new([float[][]]$Data.Inputs[$keep], [float[][]]$Data.Targets[$keep])
    $app.Check = [PSNeuron.Dataset]::new([float[][]]$Data.Inputs[$aside], [float[][]]$Data.Targets[$aside])
}

function Use-Options($Options, [int]$StopAfter, [double]$Rate, [double]$PlainRate) {
    # Takes over what was picked in the window. Some choices only make sense from a fresh start.
    $before = Get-Setup
    $fresh = $StopAfter -ne $app.StopAfter -or $Options.Start -ne $app.Options.Start
    if (-not $fresh -and $Options.Key -eq $app.Options.Key) { return }
    Stop-Training
    $app.Options = $Options.Clone()
    $app.PlainRate = $PlainRate
    $changedStop = $StopAfter -ne $app.StopAfter
    $app.StopAfter = $StopAfter
    Set-Rate $Rate
    $wasClassic = $cmbEngine.SelectedIndex -eq 1 -and -not (Test-ClassicFits)
    if ($wasClassic) { $cmbEngine.SelectedIndex = 0 }
    Update-OptionsButton
    if ($changedStop) { Set-Practice $app.Whole }
    if ($fresh) { $lossView.KeepAsEarlier(); Use-Network (New-Network) }
    else { $app.Net.UseOptions($app.Options); $app.Classic = $null; Update-Everything }
    $on = Format-Options $app.Options $app.StopAfter
    Set-Note 'More options' "$(if ($on) { "Now on: $on." } else { 'Everything is back to the usual settings.' })$(if ($wasClassic) { ' The engine is C# again, because the readable one only takes plain steps.' })"
    Show-OptionChange $before
}

# The readable engine takes one plain step after every example, and nothing else.
function Test-ClassicFits { $app.Options.IsPlain -and -not $app.StopAfter }

function Show-OptionChange($Before) {
    # Says what is different now. One change gets its full story, several get a list.
    $changed = foreach ($row in $optionRows) {
        $v = Get-OptionValue $app.Options $app.StopAfter $row.Key
        if ($v -eq (Get-OptionValue $Before.Options $Before.StopAfter $row.Key)) { continue }
        @{ Row = $row; Choice = $row.Choices | Where-Object { $_.Value -eq $v } | Select-Object -First 1 }
    }
    $changed = @($changed)
    if (-not $changed.Count) { return }
    $rate = if ([math]::Abs($Before.Rate - $sldRate.Value) -gt 1e-7) { " The learning rate went from $($Before.Rate) to $($sldRate.Value) to suit it." }
    if ($changed.Count -eq 1) {
        $c = $changed[0]
        $title = if ($c.Choice.Value -eq $c.Row.Usual) { "You set $($c.Row.Name.ToLower()) back to the usual" } else { "You chose: $($c.Choice.Title.Substring(0, 1).ToLower() + $c.Choice.Title.Substring(1))" }
        if ($c.Choice.Value -eq 'Adam') { $title = 'You chose: Adam' }
        $why = Get-ChoiceText $c.Row $c.Choice 'Why'
        if ($c.Choice.Value -eq $c.Row.Usual) { $why = 'Going back is a good test: if nothing changes, the option was not what made the difference.' }
        Show-Change Options $Before $title "$(Get-ChoiceText $c.Row $c.Choice 'Text')$rate" $why
        return
    }
    $on = Format-Options $app.Options $app.StopAfter
    Show-Change Options $Before "You changed $($changed.Count) options" "$(if ($on) { "Now on: $on." } else { 'All options are back to the usual settings.' })$rate" 'With several changes at once, you can''t tell which one made the difference. Compare before and after shows what they do together.'
}

# ---- the window ------------------------------------------------------------

function Set-Draft([string]$Key, $Value) {
    $d = $optionWindow
    if ($Key -eq 'StopAfter') { $d.StopAfter = [int]$Value }
    else {
        if ($Key -eq 'Method' -and $Value -ne $d.Options.Method) {
            if ($d.Options.Method -eq 'Plain') { $d.PlainRate = $d.Rate }
            $d.Rate = if ($Value -eq 'Plain') { $d.PlainRate } else { Get-PSNeuronMethodRate $Value $d.PlainRate }
        }
        $d.Options.$Key = $Value
    }
    Update-OptionWindow
}

function Show-Choice($Row, $Choice) {
    # The card on the right explains whatever the mouse is on, or what was picked last.
    $d = $optionWindow
    $text = Get-ChoiceText $Row $Choice 'Text'
    if ($Choice.Value -ne $Row.Usual) { $why = Get-ChoiceText $Row $Choice 'Why'; if ($why) { $text += "`n`nWhy: $why" } }
    if ($Row.Key -eq 'Method') {
        $from = if ($d.Options.Method -eq 'Plain') { $d.Rate } else { $d.PlainRate }
        $to = if ($Choice.Value -eq $d.Options.Method) { $d.Rate } elseif ($Choice.Value -eq 'Plain') { $from } else { Get-PSNeuronMethodRate $Choice.Value $from }
        $text += "`n`nThe learning rate $(if ($Choice.Value -eq $d.Options.Method) { 'is' } else { 'will be' }) $to. You can change it with the slider afterwards."
    }
    if ($Row.Key -eq 'StopAfter' -and -not $app.Test) { $text = "This works in the lessons that test the network on unseen examples: Troubleshooting, Digits and Next word. Here there is nothing to set aside." }
    $d.Card.Heading = $Choice.Title
    $d.Card.Note = $text
}

function Update-OptionWindow {
    $d = $optionWindow
    foreach ($b in $d.Buttons) { $b.Checked = $b.Tag.Choice.Value -eq (Get-OptionValue $d.Options $d.StopAfter $b.Tag.Row.Key) }
    $on = Format-Options $d.Options $d.StopAfter
    $d.Summary.Text = if ($on) { "On: $on." } else { 'Everything is on the usual settings.' }
    $d.Usual.Enabled = [bool]$on
}

function New-OptionWindow {
    $window = [Windows.Forms.Form]@{ Text = "More options: $($app.Lesson.Title)"; BackColor = $theme::Surface; ForeColor = $theme::Text; Font = $theme::Body; ClientSize = [Drawing.Size]::new((Px 920), (Px 540)); StartPosition = 'CenterParent'; AutoScaleMode = 'None'; FormBorderStyle = 'FixedDialog'; MinimizeBox = $false; MaximizeBox = $false; ShowInTaskbar = $false; KeyPreview = $true; Icon = $form.Icon }
    $window.add_HandleCreated({ $theme::DarkTitleBar($this) })
    $window.add_KeyDown({ if ($_.KeyCode -eq 'Escape') { $this.Close() } })
    $script:optionWindow = @{ Window = $window; Options = $app.Options.Clone(); StopAfter = $app.StopAfter; Rate = $sldRate.Value; PlainRate = (Get-Setup).PlainRate; Buttons = [Collections.Generic.List[object]]::new() }
    $d = $optionWindow
    $y = Px 14
    foreach ($row in $optionRows) {
        if ($row.Group) {
            if ($y -gt (Px 14)) { $y += Px 10 }
            $l = New-Label $row.Group $window $theme::MonoSmall $theme::Text2
            $l.SetBounds((Px 20), $y, (Px 300), (Px 20)); $y += Px 26
        }
        $l = New-Label $row.Name $window $theme::Body $theme::Text
        $l.SetBounds((Px 20), $y, (Px 160), (Px 32))
        $x = Px 184; $width = [int](((Px 392) - (Px 6) * ($row.Choices.Count - 1)) / $row.Choices.Count)
        foreach ($c in $row.Choices) {
            $b = New-Button $c.Label { Set-Draft $this.Tag.Row.Key $this.Tag.Choice.Value; Show-Choice $this.Tag.Row $this.Tag.Choice } $window
            $b.Tag = @{ Row = $row; Choice = $c }
            $b.AccessibleName = "$($row.Name): $($c.Label)"
            $b.add_MouseEnter({ Show-Choice $this.Tag.Row $this.Tag.Choice })
            $b.add_GotFocus({ Show-Choice $this.Tag.Row $this.Tag.Choice })
            if ($row.Key -eq 'StopAfter' -and -not $app.Test) { $b.Enabled = $false }
            $b.SetBounds($x, $y, $width, (Px 32)); $x += $width + (Px 6)
            $d.Buttons.Add($b)
        }
        $y += Px 42
    }
    if (-not $app.Test) {
        # Buttons that are switched off can't explain themselves.
        $l.Text = 'Stop early (not here)'
        $l.ForeColor = $theme::Muted
        $l.Tag = $optionRows[-1]
        $l.add_MouseEnter({ Show-Choice $this.Tag $this.Tag.Choices[0] })
    }
    $d.Card = [PSNeuron.Ui.NoteCard]@{ TextFont = $theme::Body }
    $d.Card.SetBounds((Px 596), (Px 14), (Px 308), (Px 440))
    $window.Controls.Add($d.Card)
    $d.Summary = New-Label '' $window $theme::Small $theme::Text2
    $d.Summary.SetBounds((Px 20), (Px 464), (Px 540), (Px 60))
    $d.Usual = New-Button 'Back to the usual settings' {
        foreach ($row in $optionRows) { Set-Draft $row.Key $row.Usual }
        $optionWindow.Card.Heading = 'The usual settings'; $optionWindow.Card.Note = 'Plain steps after every example, a steady learning rate, and no guards.'
    } $window
    $d.Usual.SetBounds((Px 596), (Px 490), (Px 196), (Px 34))
    $d.Done = New-Button 'Done' { $optionWindow.Window.Close() } $window -Primary
    $d.Done.SetBounds((Px 804), (Px 490), (Px 100), (Px 34))
    $d.Card.Heading = 'More options'
    $d.Card.Note = "The usual settings work well in every lesson, so nothing here is needed. These are the tools people add for bigger networks and harder problems.`n`nPoint at a button to read what it does. Your choices start to work when you close this window, and Undo takes them back.`n`nChange one thing at a time, or you won't know what made the difference."
    Update-OptionWindow
}

function Show-Options {
    Stop-Training
    New-OptionWindow
    $null = $optionWindow.Window.ShowDialog($form)
    $optionWindow.Window.Dispose()
    Use-Options $optionWindow.Options $optionWindow.StopAfter $optionWindow.Rate $optionWindow.PlainRate
}
