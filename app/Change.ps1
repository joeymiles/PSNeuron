# Explains each change to the network as it happens: what it did, what to expect, and what came of it.

# PlainRate is the learning rate that belongs to plain steps. Momentum and Adam need another one.
function Get-Setup { @{ Options = $app.Options.Clone(); StopAfter = $app.StopAfter; PlainRate = $(if ($app.Options.Method -eq 'Plain') { $sldRate.Value } else { $app.PlainRate }); Hidden = @($app.Hidden); Activation = $app.Net.Activation; Rate = [math]::Round([double]$app.Net.LearningRate, 5); Net = $app.Net; Loss = $(if ($app.Data) { $app.Net.Loss($app.Data) } else { 0 }); Trained = $app.Net.Epoch } }
# Weights changed by hand count as a difference, even when all settings are the same.
function Test-SameSetup($A, $B) { -not $A.Edited -and (Test-SameSettings $A $B) }
function Test-SameSettings($A, $B) { (Test-SameRace $A $B) -and $A.StopAfter -eq $B.StopAfter }
# A comparison runs for a fixed time, so stopping early has no place in it.
function Test-SameRace($A, $B) { $A.Options.Key -eq $B.Options.Key -and ($A.Hidden -join ',') -eq ($B.Hidden -join ',') -and $A.Activation -eq $B.Activation -and [math]::Abs($A.Rate - $B.Rate) -lt 1e-7 }

function Get-WeightCount([int[]]$Hidden) {
    $sizes = @($app.Net.GetSizes()[0]) + @($Hidden) + @($app.Net.GetSizes()[-1])
    $count = 0
    for ($i = 1; $i -lt $sizes.Count; $i++) { $count += ($sizes[$i - 1] + 1) * $sizes[$i] }
    $count
}
function Format-Layers([int[]]$Hidden) { if (@($Hidden).Count) { "$(@($Hidden).Count) hidden layer$(if (@($Hidden).Count -ne 1) { 's' }) ($(@($Hidden) -join ', then ') neuron$(if (@($Hidden)[-1] -ne 1) { 's' }))" } else { 'no hidden layer' } }

function Get-ChangeStart([string]$Kind, $Before) {
    # Several changes in a row, with no training in between, count as one. So does one drag of a slider.
    $c = $app.Change
    if ($c -and ((-not $c.Tried -and $c.Epoch -eq $Before.Trained) -or ($c.Kind -eq $Kind -and $app.Clock.Elapsed.TotalSeconds - $c.Time -lt 1.5))) { return $c.Before }
    $Before
}

function Show-Change([string]$Kind, $Before, [string]$Title, [string]$Text, [string]$Why) {
    if (-not $app.Data) { return }
    $Before = Get-ChangeStart $Kind $Before
    if ($app.Course) {
        # A step that asks for this very change has its own words for it.
        $step = Get-CourseStep
        if ($Kind -eq 'Edit' -and $step.Spot -eq 'Weights') { return }
        $own = @{ AddLayer = 'Layers'; Rate = 'Rate'; Activation = 'Activation'; Options = 'Options' }[[string]$step.Spot]
        if ($own -eq $Kind -and -not $app.Course.Done) { return }
    }
    if (Test-SameSetup $Before (Get-Setup)) { $app.Change = $null; Show-Guide; return }
    $app.Change = @{ Kind = $Kind; Before = $Before; Title = $Title; Text = $Text; Why = $Why; Tried = $false; From = $app.Net.LossHistory.Count; Loss = $app.Net.Loss($app.Data); Epoch = $app.Net.Epoch; Time = $app.Clock.Elapsed.TotalSeconds }
    if ($app.Running) { $app.Change.Tried = $true }
    # The step's amber frame would point at something else meanwhile. Show-Guide brings it back.
    if ($app.Spot) { $app.Spot.Spot = $false }
    Update-Change
}

function Update-Change {
    # The last line follows the training, so the effect can be watched as it happens.
    $c = $app.Change
    if (-not $c) { return }
    if ($app.Running) { $c.Tried = $true }
    $epochs = $app.Net.LossHistory.Count - $c.From
    $edge = $theme::Blue; $done = $false
    $task = 'Press Train and watch the red loss line at the bottom left.'
    if ($c.Tried -and $epochs -ge 1) {
        $now = $app.Net.Loss($app.Data)
        $was = $c.Before.Loss
        $lead = "{0:N0} epoch{1} later, the loss is {2}. " -f $epochs, $(if ($epochs -ne 1) { 's' }), (Format-Loss $now)
        if (-not $c.Before.Trained) { $task = "${lead}It was $(Format-Loss $c.Loss) when you made the change, before any training." }
        else {
            $verdict = if ($now -lt $was * 0.9) { 'lower, which is better' } elseif ($now -gt $was * 1.1) { 'higher, which is worse so far' } else { 'about the same' }
            $task = "${lead}Before the change it was $(Format-Loss $was), so it is $verdict."
        }
        $advice = Get-PSNeuronAdvice $app.Net $app.Data -TestData $app.Test
        $app.Advice = $advice
        if ($advice.Mood -eq 'Bad') { $task += " The coach says: $($advice.Title.Substring(0, 1).ToLower() + $advice.Title.Substring(1))." }
        $done = $advice.Mood -eq 'Good' -and $now -lt $was * 1.1
        if ($done) { $edge = $theme::Green }
    }
    $guide.SetCurve($null, [double]::NaN)
    if ($c.Kind -eq 'Activation' -and $app.Hidden.Count) { $guide.SetCurve($app.Net.Activation, [double]::NaN) }
    $guide.Show('You changed something', $c.Title, $c.Text, $c.Why, $task, $done, $edge)
    $buttons = @()
    if (-not $app.Running) { $buttons += @{ Text = 'Train'; Click = { Start-Training }; Primary = $true } }
    # The comparison starts from new random weights, so it has nothing to say about weights set by hand.
    if (-not (Test-SameRace $c.Before (Get-Setup))) { $buttons += @{ Text = 'Compare before and after'; Click = { Show-Compare Change } } }
    $buttons += @{ Text = 'Undo'; Click = { Undo-Change } }
    $buttons += @{ Text = $(if ($app.Course) { 'Back to the course' } else { 'Back to the coach' }); Click = { $app.Change = $null; Show-Guide } }
    Set-GuideButtons $buttons
}

function Show-Guide {
    # Whatever belongs at the bottom when no change is being explained.
    if ($app.Spot) { $app.Spot.Spot = $true }
    if ($app.Course) { Update-CourseText } else { Update-Curve; Update-Coach -Now }
}

function Use-Setup($Setup) {
    # Brings back settings, and the network that had them if there is one.
    Stop-Training
    $app.Change = $null
    $app.Hidden = @($Setup.Hidden)
    $app.Options = $Setup.Options.Clone()
    $app.PlainRate = $Setup.PlainRate
    if ($app.StopAfter -ne $Setup.StopAfter) { $app.StopAfter = $Setup.StopAfter; Set-Practice $app.Whole }
    if ($cmbEngine.SelectedIndex -eq 1 -and -not (Test-ClassicFits)) { $cmbEngine.SelectedIndex = 0 }
    Update-OptionsButton
    Set-Rate $Setup.Rate
    $app.Loading = $true
    $cmbActivation.SelectedItem = $Setup.Activation
    $app.Loading = $false
    $net = if ($Setup.Net) { $Setup.Net } else { $lossView.KeepAsEarlier(); New-Network }
    $net.Activation = $Setup.Activation
    $net.LearningRate = $Setup.Rate
    if ($net.GetOptions().Key -ne $app.Options.Key) { $net.UseOptions($app.Options) }
    Use-Network $net
}

function Undo-Change {
    $before = $app.Change.Before
    $l = $network.SelectedLayer; $n = $network.SelectedIndex
    Use-Setup $before
    if ($l -ge 1 -and $l -le $app.Net.LayerCount -and $n -lt $app.Net.GetSizes()[$l]) { Select-Neuron $l $n }
    Show-Guide
    if ($before.Edited) { Set-Note 'Undone' 'Every weight is back to what it was before you changed it by hand.'; return }
    Set-Note 'Undone' "Back to $(Format-Layers $before.Hidden), $($before.Activation), learning rate $($before.Rate)$(if ($on = Format-Options $before.Options $before.StopAfter) { ", $on" })."
}

# ---- weights changed by hand -----------------------------------------------

function Copy-Network($Net) {
    $copy = [PSNeuron.FastNetwork]::new($Net.GetSizes(), $Net.Activation, $Net.OutputActivation, $Net.LearningRate, $Net.Seed)
    $copy.UseOptions($Net.GetOptions())
    $copy.RestoreWeights($Net.CloneWeights())
    foreach ($loss in $Net.LossHistory) { $copy.RecordEpoch($loss) }
    if ($Net.Watch) { $copy.Watch = [PSNeuron.EarlyStop]::new($Net.Watch.Check, $Net.Watch.Patience) }
    $copy
}

function Get-EditStart {
    # Taken before the weights change, so that Undo has something to go back to.
    $before = Get-Setup
    $app.Moved = if ($app.Running) { '' } else { 'Weights' }
    $c = $app.Change
    if (-not ($c -and $c.Before.Edited -and $c.Epoch -eq $app.Net.Epoch)) { $before.Net = Copy-Network $app.Net }
    $before
}

function Show-EditChange([string]$What, $Before) {
    if (-not $app.Data) { return }
    $start = Get-ChangeStart Edit $Before
    if ([object]::ReferenceEquals($start.Net, $app.Net)) { $start.Net = $Before.Net }
    $start.Edited = $true
    $l = $network.SelectedLayer; $n = $network.SelectedIndex
    $name = Get-NeuronName $l $n
    $was = Format-Loss $start.Loss; $now = Format-Loss $app.Net.Loss($app.Data)
    $loss = if ($was -eq $now) { "The loss is still $now." } else { "The loss went from $was to $now at once, without any training." }
    switch ($What) {
        'Randomize' { Show-Change Edit $Before "You gave $name new random weights" "Whatever this neuron had learned is gone, and the rest of the network still counts on it. $loss" 'Training can find it a new job. It may well end up doing something else than before.' }
        'ClearBias' { Show-Change Edit $Before "You set the bias of $name to 0" "The bias is a push the neuron always gets. Now only its inputs decide. $loss" 'Training is free to move the bias away from 0 again, if that lowers the loss.' }
        default { Show-Change Edit $Before "You changed a weight of $name" $loss 'Training does the same, but to every weight at once, and each time in the direction that makes the loss smaller.' }
    }
}

# ---- what each change means ------------------------------------------------

function Show-LayerChange($Before) {
    $now = @($app.Hidden); $was = @($Before.Hidden)
    $weights = "That makes $('{0:N0}' -f (Get-WeightCount $now)) weights to learn instead of $('{0:N0}' -f (Get-WeightCount $was))."
    $hint = switch ($app.LessonName) {
        'Neuron' { ' This problem needs only one straight border, so hidden layers mostly add work here.' }
        'XOR' { if ($now.Count) { ' For this puzzle, one hidden layer is enough.' } }
        'Fault' { ' Adding up the right words is often enough to find a cause, so this lesson works even without hidden layers. Compare settings shows it.' }
        'Words' { ' Here the first layer gives every word its own set of weights, so words that are used alike can end up with similar ones.' }
        'Health' { ' In this lesson the narrow middle layer matters most: it forces the network to sum up six readings in a few numbers.' }
    }
    if ($now.Count -gt $was.Count) {
        if ($now.Count -eq 1) {
            $text = "The answer used to come straight from the inputs. $(if ($now[0] -eq 1) { 'Now one neuron sits in between, and the answer only gets to see what it finds.' } else { "Now $($now[0]) neurons sit in between. Each looks for something of its own, and the answer combines what they find." }) $weights"
            $why = 'One neuron alone can only draw a straight border. Several together can draw corners and curves.'
        }
        else {
            $text = "Layer $($now.Count) doesn't see the inputs. It works with what layer $($now.Count - 1) found, so the network can build bigger ideas out of smaller ones. $weights"
            $why = "Deeper networks can draw more complicated shapes, but they take longer to train and memorize more easily."
        }
        Show-Change Layers $Before "You added hidden layer $($now.Count)" $text "$why$hint"
    }
    else {
        $text = if ($now.Count) { "The network is shallower now: $(Format-Layers $now). The answer listens to layer $($now.Count) directly. $weights" } else { "Nothing sits between the inputs and the answer any more. $weights" }
        $why = if ($now.Count) { 'A smaller network trains faster and memorizes less. If the problem needs the extra layer, the loss will stop at a higher level.' } else { 'Without hidden neurons, the network can only weigh the inputs against each other. On a map, that is one straight border.' }
        Show-Change Layers $Before 'You removed a hidden layer' $text "$why$hint"
    }
}

function Show-NeuronChange($Before, [int]$Layer, [int]$By) {
    $n = $app.Hidden[$Layer]
    $weights = "$('{0:N0}' -f (Get-WeightCount $app.Hidden)) weights in all, it had $('{0:N0}' -f (Get-WeightCount $Before.Hidden))."
    if ($By -gt 0) {
        Show-Change Neurons $Before "You added a neuron to layer $($Layer + 1)" "Layer $($Layer + 1) now has $n neurons: $weights The answers haven't changed yet, because nothing listens to the new neuron until you train." 'Each neuron adds one more bend to what the network can draw. With too few, it can''t make the shape. Extra ones cost time and make memorizing easier.'
    }
    else {
        Show-Change Neurons $Before "You removed a neuron from layer $($Layer + 1)" "Layer $($Layer + 1) now has $n neuron$(if ($n -ne 1) { 's' }): $weights $(if ($n -eq 1) { 'It keeps what it learned, but has' } else { 'The others keep what they learned, but have' }) to make up for the missing one." 'Fewer neurons means simpler shapes and less to train. Take away too many, and the loss gets stuck however long you train.'
    }
}

function Show-RateChange($Before) {
    $now = (Get-Setup).Rate; $was = (Get-ChangeStart Rate $Before).Rate
    if ([math]::Abs($now - $was) -lt 1e-7) {
        # Back to where it was. Another change may still stand.
        if (Test-SameSetup $app.Change.Before (Get-Setup)) { $app.Change = $null; Show-Guide } else { Update-Change }
        return
    }
    $up = $now -gt $was
    $times = if ($up) { $now / $was } else { $was / $now }
    $size = "$('{0:0.#}' -f $times) times $(if ($up) { 'bigger' } else { 'smaller' })"
    $why = if ($up) { 'Bigger steps learn faster, until they jump over the answer. Then the loss line zigzags or shoots up.' } else { 'Smaller steps are safer and settle more precisely, but take longer to get anywhere.' }
    Show-Change Rate $Before "You $(if ($up) { 'raised' } else { 'lowered' }) the learning rate from $was to $now" "$(if ($app.Options.BatchSize -eq 1) { 'After each example' } else { 'At each step' }), every weight moves a little to shrink the mistake. The learning rate sets how far. The steps are now $size than before." $why
}

function Show-ActivationChange($Before) {
    $name = $app.Net.Activation
    if (-not $app.Hidden.Count) {
        Show-Change Activation $Before "You chose $name, but nothing uses it yet" 'The activation is the curve inside hidden neurons, and this network has none. The result will be the same as before.' 'Add a hidden layer first. Then this choice starts to matter.'
        return
    }
    Show-Change Activation $Before "You switched the hidden neurons to $name" "$($activationNotes[$name]) The weights stayed the same, so the answers shift until you train." 'Every hidden neuron adds up its inputs and then bends the total with this curve. The bend is what lets layers do more than a straight line.'
}
