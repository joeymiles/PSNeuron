# Compares settings by training each of them from the same number of random starts.

function New-PSNeuronRace {
    <#
    .SYNOPSIS
      Sets up a comparison of activations, learning rates or network sizes on the same data.
    .EXAMPLE
      $race = New-PSNeuronRace $data -By Activation -Hidden 8, 8 -LearningRate 0.1 -Epochs 600
      $null = $race.Run([double]::MaxValue)
      Get-PSNeuronRaceResult $race
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)] [PSNeuron.Dataset]$Data,
        [ValidateSet('Activation', 'LearningRate', 'Size')] [string]$By = 'Activation',
        [int[]]$Hidden = @(),
        [string]$Activation = 'tanh',
        [string]$OutputActivation = 'Sigmoid',
        [double]$LearningRate = 0.1,
        # The hidden layers to compare with -By Size.
        [object[]]$Sizes = @(@(), @(2), @(8), @(8, 8)),
        [ValidateRange(1, 1000000)] [int]$Epochs = 300,
        [ValidateRange(1, 99)] [int]$Starts = 5
    )
    $race = [PSNeuron.Race]::new($Data, $Epochs)
    $choices = switch ($By) {
        'Activation' { foreach ($a in 'Sigmoid', 'tanh', 'ReLU') { @{ Label = $a; Activation = $a } } }
        'LearningRate' { foreach ($f in 0.1, 1, 10) { $r = [math]::Clamp($LearningRate * $f, 0.001, 5.0); @{ Label = 'rate ' + $r.ToString('0.####'); LearningRate = $r } } }
        'Size' { foreach ($s in $Sizes) { @{ Label = $(if (@($s).Count) { "$(@($s) -join '+') neuron$(if ("$s" -ne '1') { 's' })" } else { 'no hidden layer' }); Hidden = [int[]]@($s) } } }
    }
    foreach ($c in $choices) {
        $h = if ($c.ContainsKey('Hidden')) { $c.Hidden } else { $Hidden }
        $p = @{ Inputs = $Data.InputCount; Outputs = $Data.OutputCount; OutputActivation = $OutputActivation
            Activation = $c.Activation ?? $Activation; LearningRate = $c.LearningRate ?? $LearningRate }
        if (@($h).Count) { $p.Hidden = $h }
        $race.Lanes.Add([PSNeuron.Lane]@{ Label = $c.Label; Networks = [PSNeuron.FastNetwork[]]@(foreach ($seed in 1..$Starts) { New-PSNeuronNetwork @p -Seed $seed }) })
    }
    $race
}

function Get-PSNeuronRaceResult {
    <#
    .SYNOPSIS
      One row per setting: how well its typical run did, how soon it got there, and what the coach says about it.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)] [PSNeuron.Race]$Race,
        [PSNeuron.Dataset]$TestData,
        # The share of the error that has to go before a run counts as ready.
        [ValidateRange(0.01, 0.99)] [double]$Goal = 0.9
    )
    foreach ($lane in $Race.Lanes) {
        $net = $lane.Typical()
        $advice = Get-PSNeuronAdvice $net $Race.Data
        $guess = $advice.Checkup.GuessLoss
        $curve = $lane.Curve()
        $ready = 0
        for ($e = 0; $e -lt $curve.Count; $e++) { if ($curve[$e] -le (1 - $Goal) * $guess) { $ready = $e + 1; break } }
        $worked = @($lane.Networks | Where-Object { $_.LossHistory[$_.LossHistory.Count - 1] -le (1 - $Goal) * $guess }).Count
        [pscustomobject]@{
            Label    = $lane.Label
            Learned  = if ([double]::IsNaN($advice.Learned)) { 0.0 } else { [math]::Clamp($advice.Learned, 0.0, 1.0) }
            Accuracy = $net.Accuracy($(if ($TestData) { $TestData } else { $Race.Data }))
            # The first epoch at which the goal was reached. 0 means never.
            ReadyAt  = $ready
            Worked   = $worked
            Starts   = $lane.Networks.Count
            Verdict  = $advice.Title
            Network  = $net
        }
    }
}
