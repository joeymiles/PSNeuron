# Compares settings by training each of them from the same number of random starts.

function Get-PSNeuronMethodRate {
    <#
    .SYNOPSIS
      A sensible learning rate for a method, given one that works for plain steps.
    .DESCRIPTION
      Momentum adds steps up to about ten times the size, and Adam moves every weight by about the
      learning rate itself, so both need a smaller one. These are starting points that worked in the lessons.
    #>
    param([Parameter(Mandatory, Position = 0)] [ValidateSet('Plain', 'Momentum', 'Adam')] [string]$Method, [Parameter(Mandatory, Position = 1)] [double]$PlainRate)
    switch ($Method) {
        'Plain' { Get-NearbyRate $PlainRate }
        'Momentum' { Get-NearbyRate ($PlainRate * 0.3) }
        'Adam' { [math]::Max(0.005, (Get-NearbyRate ($PlainRate * 0.05))) }
    }
}

function New-PSNeuronRace {
    <#
    .SYNOPSIS
      Sets up a comparison of activations, learning rates, network sizes or learning methods on the same data.
    .DESCRIPTION
      With -By Method, LearningRate is the one for plain steps. Momentum and Adam get a rate that suits them.
    .EXAMPLE
      $race = New-PSNeuronRace $data -By Activation -Hidden 8, 8 -LearningRate 0.1 -Epochs 600
      $null = $race.Run([double]::MaxValue)
      Get-PSNeuronRaceResult $race
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)] [PSNeuron.Dataset]$Data,
        [ValidateSet('Activation', 'LearningRate', 'Size', 'Method')] [string]$By = 'Activation',
        [int[]]$Hidden = @(),
        [string]$Activation = 'tanh',
        [string]$OutputActivation = 'Sigmoid',
        [double]$LearningRate = 0.1,
        # The hidden layers to compare with -By Size.
        [object[]]$Sizes = @(@(), @(2), @(8), @(8, 8)),
        [ValidateRange(1, 1000000)] [int]$Epochs = 300,
        [ValidateRange(1, 99)] [int]$Starts = 5,
        # Training options that every lane gets.
        [PSNeuron.TrainingOptions]$Options = [PSNeuron.TrainingOptions]::new()
    )
    $race = [PSNeuron.Race]::new($Data, $Epochs)
    $choices = switch ($By) {
        'Activation' { foreach ($a in 'Sigmoid', 'tanh', 'ReLU', 'Leaky ReLU', 'GELU') { @{ Label = $a; Activation = $a } } }
        'LearningRate' { foreach ($f in 0.1, 1, 10) { $r = [math]::Clamp($LearningRate * $f, 0.001, 5.0); @{ Label = 'rate ' + $r.ToString('0.####'); LearningRate = $r } } }
        'Method' { foreach ($m in 'Plain', 'Momentum', 'Adam') { $r = Get-PSNeuronMethodRate $m $LearningRate; @{ Label = "$m, rate $r"; Method = $m; LearningRate = $r } } }
        'Size' { foreach ($s in $Sizes) { @{ Label = $(if (@($s).Count) { "$(@($s) -join '+') neuron$(if ("$s" -ne '1') { 's' })" } else { 'no hidden layer' }); Hidden = [int[]]@($s) } } }
    }
    foreach ($c in $choices) {
        $h = if ($c.ContainsKey('Hidden')) { $c.Hidden } else { $Hidden }
        $p = @{ Inputs = $Data.InputCount; Outputs = $Data.OutputCount; OutputActivation = $OutputActivation
            Activation = $c.Activation ?? $Activation; LearningRate = $c.LearningRate ?? $LearningRate }
        if (@($h).Count) { $p.Hidden = $h }
        $o = $Options.Clone()
        $o.ScheduleEpochs = $Epochs
        if ($c.Method) { $o.Method = $c.Method }
        $race.Lanes.Add((New-RaceLane $c.Label $p $o $Starts))
    }
    $race
}

function New-RaceLane([string]$Label, [hashtable]$Network, [PSNeuron.TrainingOptions]$Options, [int]$Starts) {
    $all = foreach ($seed in 1..$Starts) {
        $net = New-PSNeuronNetwork @Network -Seed $seed
        $net.UseOptions($Options)
        $net.Reset($seed)
        $net
    }
    [PSNeuron.Lane]@{ Label = $Label; Networks = [PSNeuron.FastNetwork[]]@($all) }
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
