# Looks at how a network is really doing and says what that means and what to try next.
# tests/Test-Advice.ps1 follows the advice on real training runs to check that it helps.

function Get-NearbyRate([double]$Rate) {
    # 1, 2 or 5 times a power of ten, which are the stops on the window's slider.
    $steps = 0.001, 0.002, 0.005, 0.01, 0.02, 0.05, 0.1, 0.2, 0.5, 1, 2, 5
    $steps | Sort-Object { [math]::Abs([math]::Log($_ / $Rate)) } | Select-Object -First 1
}

function Get-PSNeuronAdvice {
    <#
    .SYNOPSIS
      Says in plain words how training is going, why, and what to try next.
    .DESCRIPTION
      Everything it says comes from measurements of this network: how the loss has moved, how it
      compares with always giving the average answer, and how many neurons still react.
      Each entry in Try holds the settings to change: LearningRate, Activation, Hidden and Fresh.
      Options holds training options to change, by name.
    .PARAMETER TestData
      Rows the network did not learn from. With them it can also spot memorizing.
    .EXAMPLE
      Get-PSNeuronAdvice $net $data | Format-List
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)] [PSNeuron.FastNetwork]$Network,
        [Parameter(Mandatory, Position = 1)] [PSNeuron.Dataset]$Data,
        [PSNeuron.Dataset]$TestData
    )
    $c = [PSNeuron.Checkup]::new($Network, $Data, 300)
    $epochs = $Network.LossHistory.Count
    $sizes = $Network.GetSizes()
    $hidden = @(if ($sizes.Count -gt 2) { $sizes[1..($sizes.Count - 2)] })
    $rate = [double]$Network.LearningRate
    $kind = $Network.Activation
    $yesNo = $Network.OutputActivation -eq 'Softmax' -or ($Network.OutputActivation -eq 'Sigmoid' -and $Data.OutputCount -eq 1)
    # Averaged over recent epochs, because a single one can be lucky or unlucky.
    $learned = if ($epochs -and $c.GuessLoss -gt 0) { 1 - $c.Now / $c.GuessLoss } else { $c.Learned }
    $gain = if ($epochs -ge 8 -and $c.Now -gt 0) { $c.Before / $c.Now - 1 } else { 1.0 }
    $right = Format-Percent $c.Accuracy
    $score = if ($yesNo) { "It gets $right right." } else { "It has removed $(Format-Percent $learned) of the error you get by always guessing the average." }

    # Outputs without a limit of their own go wrong at much lower rates.
    $most = $Network.OutputActivation -eq 'Sigmoid' ? 1.0 : 0.1
    $options = $Network.GetOptions()
    if ($options.Method -eq 'Adam') { $most = 0.01 } elseif ($options.Method -eq 'Momentum') { $most /= 5 }
    $lower = Get-NearbyRate ([math]::Min($most, ($learned -gt 0.1 ? $rate / 4 : $rate / 10)))
    $higher = Get-NearbyRate ([math]::Max($rate, [math]::Min($most, $rate * 5)))
    $useLower = @{ Label = "Lower the learning rate to $lower"; LearningRate = $lower; Fresh = $learned -le 0.1 }
    $useHigher = @{ Label = "Raise the learning rate to $higher"; LearningRate = $higher }
    $useTanh = if ($rate -gt 0.2) { @{ Label = "Switch to tanh, rate $lower"; Activation = 'tanh'; LearningRate = $lower; Fresh = $true } }
    else { @{ Label = 'Switch to tanh'; Activation = 'tanh'; Fresh = $true } }
    $useLeaky = @{ Label = 'Switch to Leaky ReLU'; Activation = 'Leaky ReLU'; Fresh = $true }
    $startOver = @{ Label = 'Start over'; Fresh = $true }
    $addLayer = @{ Label = 'Add a hidden layer'; Hidden = @(8); Fresh = $true }
    $addNeurons = @{ Label = 'Use more neurons'; Hidden = @($hidden | ForEach-Object { [math]::Max(8, $_) }); Fresh = $true }

    $say = { param($State, $Title, $Text, $Why, $Try, $Mood = 'Bad')
        [pscustomobject]@{
            State = $State; Title = $Title; Text = $Text; Why = $Why; Mood = $Mood; Try = @($Try | Where-Object { $_ })
            Learned = $learned; Checkup = $c
        }
    }

    if (-not $epochs) {
        return & $say 'New' 'It has not learned anything yet' "Every weight is a random number, so the answers are noise. $score" 'Training will try each example, measure the mistake, and nudge the weights to make it smaller.' @() 'Plain'
    }
    if ([double]::IsNaN($c.Now) -or [double]::IsInfinity($c.Now)) {
        return & $say 'BlewUp' 'The numbers blew up' 'The weights grew until they were too big to calculate with.' 'Each nudge was so large that it made the next mistake bigger, and so did the one after that. People call this exploding.' @{ Label = "Lower the learning rate to $lower"; LearningRate = $lower; Fresh = $true }
    }
    if ($epochs -lt 12 -and $Data.Count -lt 1000) {
        return & $say 'Early' 'It has just started' "$(if ($epochs -eq 1) { "After one epoch, the loss is $(Format-Short $c.Now)." } else { "Loss went from $(Format-Short $c.First) after the first epoch to $(Format-Short $c.Now) after $epochs." }) $score" 'A few epochs are too few to judge by. Keep going and watch the red line.' @() 'Plain'
    }

    if ($learned -lt 0.9) {
        if ($options.Start -eq 'Zero' -and $c.HiddenNeurons -and $epochs -ge 20) {
            return & $say 'Copies' 'All its neurons are copies of each other' "Every weight started at 0. $score" 'Neurons that start the same get the same corrections, so they stay the same and never share out the work. That is why the start has to be random.' @{ Label = 'Start with random weights'; Options = @{ Start = 'Xavier' }; Fresh = $true }
        }
        if ($c.HiddenNeurons -and $c.Silent -eq $c.HiddenNeurons) {
            return & $say 'AllSilent' 'Every hidden neuron has gone silent' "$(if ($c.HiddenNeurons -eq 1) { 'The only hidden neuron says 0, whatever you show it.' } else { "All $($c.HiddenNeurons) hidden neurons say 0, whatever you show them." }) $score" 'ReLU says 0 for any sum below zero, and it is flat there, so training gets no hint which way to move. Big steps can push every neuron into that zone, and they can''t climb out.' @($useLower, $useTanh | ForEach-Object { $_.Fresh = $true; $_ })
        }
        if ($c.HiddenNeurons -and $c.Stuck -ge 0.4 * $c.HiddenNeurons -and $gain -lt 0.1) {
            return & $say 'Stuck' $(if ($c.Stuck -eq 1) { 'A neuron is pushed to its limit' } else { 'Many neurons are pushed to their limit' }) "$(if ($c.HiddenNeurons -eq 1) { 'The only hidden neuron gives' } else { "$($c.Stuck) of $($c.HiddenNeurons) hidden neurons give$(if ($c.Stuck -eq 1) { 's' })" }) nearly the same extreme answer to everything. $score" "The sums got so large that they sit on the flat end of the $kind curve. A nudge there changes almost nothing, so learning stops. Steps that are too big usually cause this." @(@{ Label = "Lower the learning rate to $lower"; LearningRate = $lower; Fresh = $true })
        }
        if (-not $hidden.Count -and $gain -lt 0.02 -and $epochs -ge 30) {
            return & $say 'NoHidden' 'It can only draw one straight line' "$score The loss has stopped falling." 'Without a hidden layer, the network can only add up its inputs and compare the total with a limit. On a map that is one straight border. More training will not help. It needs neurons in between.' $addLayer
        }
        $jumpy = $c.Jumpiness -gt 0.04 -and $c.Worse -gt 0.3
        if ($jumpy -and $epochs -ge 20 -and $learned -lt 0.1) {
            return & $say 'TooFast' 'The steps are too big' "The loss keeps jumping up and down, and it is no better than guessing. $score" "Picture walking down into a valley with giant strides: you step over the bottom every time. The learning rate, $rate, sets the size of the stride." @($useLower)
        }
        if ($c.HiddenNeurons -and $c.HiddenNeurons -lt 4 -and $gain -lt 0.02 -and $epochs -ge 60) {
            return & $say 'TooSmall' 'The network is too small for this' "$score With $($c.HiddenNeurons) hidden neuron$(if ($c.HiddenNeurons -ne 1) { 's' }), the loss has nearly stopped falling." 'Each hidden neuron can add one bend to the answer. With so few, it can''t make the shape this problem needs. This is called underfitting.' $addNeurons
        }
        if ($c.Silent -ge 0.3 * $c.HiddenNeurons -and $c.Silent -gt 0 -and $gain -lt 0.02 -and $epochs -ge 30) {
            return & $say 'SomeSilent' "$($c.Silent) of $($c.HiddenNeurons) hidden neurons $(if ($c.Silent -eq 1) { 'does' } else { 'do' }) nothing" "$(if ($c.Silent -eq 1) { 'It says' } else { 'They say' }) 0 for every example, and the loss has nearly stopped falling. $score" 'ReLU gives 0 for any sum below zero, and a neuron that is always there gets no hint how to improve. The few that are left can''t do the job. tanh has no dead zone like that, and Leaky ReLU keeps a small slope there.' @($useTanh, $useLeaky, $startOver)
        }
        if ($jumpy -and $gain -lt 0.02 -and $epochs -ge 150) {
            return & $say 'Bouncing' 'It is bouncing around the answer' "The loss moves about $(Format-Percent $c.Jumpiness) up or down each epoch but no longer gets lower overall. $score" "The steps are too big to settle into the best spot. Smaller ones, set by the learning rate, let it get closer." @($useLower)
        }
        if ($options.Schedule -ne 'Steady' -and $epochs -ge 30 -and $Network.CurrentRate -lt 0.05 * $rate -and $gain -lt 0.1) {
            return & $say 'SlowedDown' 'It has slowed down all the way' "$score The steps are only $(Format-Percent ($Network.CurrentRate / $rate)) of the size they started with." 'Your setting shrinks the steps as training goes on, and they have reached their smallest. It ran out of steps before it had learned enough.' @(@{ Label = 'Keep the steps steady'; Options = @{ Schedule = 'Steady' } }) 'Slow'
        }
        if (($options.WeightDecay -ge 0.01 -or $options.Dropout -ge 0.5) -and $epochs -ge 30 -and $gain -lt 0.05) {
            $what, $off = if ($options.WeightDecay -ge 0.01) { "Weight decay of $([math]::Round($options.WeightDecay, 4)) pulls every weight towards 0", @{ WeightDecay = 0.0 } } else { "Dropout sends $(Format-Percent $options.Dropout) of the hidden neurons away for every example", @{ Dropout = 0.0 } }
            return & $say 'HeldBack' 'A guard is holding it back' "$score The loss has nearly stopped falling." "$what. That is meant to stop it from memorizing. Here it also stops it from learning, so it underfits." @(@{ Label = "Turn off $(if ($off.Contains('Dropout')) { 'dropout' } else { 'weight decay' })"; Options = $off; Fresh = $learned -le 0.1 }) 'Slow'
        }
        # How many epochs until the loss halves at this pace.
        $size = [math]::Clamp([int][math]::Floor($epochs / 8), 1, 200)
        $halving = if ($gain -gt 0) { [math]::Log(2) / [math]::Log(1 + $gain) * $size } else { [double]::PositiveInfinity }
        if ($halving -gt 3 * $epochs -and $epochs -ge 30) {
            $slowCurve = $kind -eq 'Sigmoid' -and $hidden.Count
            $why = if ($slowCurve) { 'Sigmoid is gentle: at its steepest it passes on a quarter of the correction, and less with every layer. That is called the vanishing gradient. Training often sits still for a long time and then suddenly drops.' }
            else { 'The loss often sits on a flat stretch before it drops. Small steps take a long time to cross it, so waiting can work, and bigger steps can be quicker.' }
            $faster = if ($higher -gt $rate) { $useHigher }
            $bigger = if ($hidden.Count) { @{ Label = 'Use more neurons'; Hidden = @($hidden | ForEach-Object { [math]::Min(32, $_ * 2) }); Fresh = $true } }
            $tries = if ($slowCurve) { $faster, $useTanh } elseif ($learned -gt 0.25) { $bigger, $faster } else { $faster, $bigger }
            return & $say 'Slow' 'It is hardly moving' "$score The loss has barely changed over the last $('{0:N0}' -f (2 * $size)) epochs." $why $tries 'Slow'
        }
        return & $say 'Improving' 'It is learning' "Loss fell from $(Format-Short $c.First) to $(Format-Short $c.Now). $score" 'Each nudge makes the next guess a little less wrong. While the red line heads down, the best thing to do is wait.' @() 'Good'
    }

    if ($TestData) {
        $unseen = $Network.Accuracy($TestData)
        $both = "It gets $right of its practice examples right, but $(Format-Percent $unseen) of examples it has never seen."
        if ($c.Accuracy - $unseen -gt 0.12) {
            return & $say 'Memorizing' 'It is memorizing, not learning' $both "With only $('{0:N0}' -f $Data.Count) examples, it can remember each one instead of finding what they have in common. This is called overfitting. The best cure is more examples." @() 'Slow'
        }
        return & $say 'Good' 'It works on examples it has never seen' ($both -replace ', but', ' and') 'That second number is the one that counts. The gap between the two is how much it memorized instead of learned.' @() 'Good'
    }
    if ($c.Jumpiness -gt 0.2 -and $epochs -ge 60 -and $gain -lt 0.1) {
        return & $say 'GoodButRough' 'It has learned this, but it can''t settle' "$score The loss still jumps about $(Format-Percent $c.Jumpiness) each epoch." 'It is near the best answer and keeps stepping past it. Many people start with big steps and finish with small ones.' @($useLower) 'Good'
    }
    if ($gain -ge 0.05 -and $learned -lt 0.99) {
        return & $say 'Polishing' 'It has the idea and is polishing it' $score 'The big mistakes are gone, so there is less to correct and each step helps less. That is why the line flattens out.' @() 'Good'
    }
    $why = if ($yesNo) { 'The network is big enough for the shape of the problem, and the steps are small enough to settle. More training will change little.' }
    else { 'More training will change little. What is left may be randomness in the data, which no network can predict.' }
    & $say 'Good' 'It has learned this' $score $why @() 'Good'
}

# 100% always means all of them, so 99.7% shows as 99%.
function Format-Percent([double]$Share) { "$([math]::Clamp([math]::Round($Share * 100.0), 0.0, $(if ($Share -lt 1) { 99.0 } else { 100.0 })))%" }

function Format-Short([double]$Value) { if ([math]::Abs($Value) -lt 0.001) { $Value.ToString('0.######') } else { $Value.ToString('0.####') } }
