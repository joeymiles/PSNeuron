# PSNeuron: small neural networks you can build, train and look inside from PowerShell.

$ErrorActionPreference = 'Stop'

# Compiled at import, so there is nothing to install. Without '-optimize+' it runs several times slower.
if (-not ('PSNeuron.FastNetwork' -as [type])) {
    Add-Type -Path (Get-ChildItem (Join-Path $PSScriptRoot 'Engine' '*.cs')).FullName -CompilerOptions '-optimize+' -IgnoreWarnings
}
. (Join-Path $PSScriptRoot 'Classic' 'NeuralNetwork.ps1')
. (Join-Path $PSScriptRoot 'Data.ps1')
. (Join-Path $PSScriptRoot 'Text.ps1')
. (Join-Path $PSScriptRoot 'Advice.ps1')
. (Join-Path $PSScriptRoot 'Compare.ps1')
. (Join-Path $PSScriptRoot 'Score.ps1')

function New-PSNeuronNetwork {
    <#
    .SYNOPSIS
      Creates a feed-forward network with random starting weights.
    .PARAMETER Hidden
      Neurons in each hidden layer, for example 8 or 6,4. Leave it out for no hidden layer.
    .PARAMETER OutputActivation
      Sigmoid for yes/no, Softmax to pick one of several classes, Linear to predict any number.
    .PARAMETER Seed
      The same seed always gives the same starting weights and training order.
    .PARAMETER Method
      Plain moves each weight straight against its mistake. Momentum keeps part of the last step going.
      Adam gives every weight a step size of its own, and needs a much lower learning rate, such as 0.005.
    .PARAMETER BatchSize
      How many examples share one step. 1 steps after every example, 0 uses all of them for each step.
    .PARAMETER Schedule
      Steady keeps the learning rate. Cosine lowers it bit by bit over ScheduleEpochs. Warmup raises it
      during the first tenth and then lowers it.
    .PARAMETER WeightDecay
      Pulls every weight a little towards 0 at each step, for example 0.01. With Adam this is AdamW.
    .PARAMETER Dropout
      The share of hidden neurons that sit out each training example, for example 0.25.
    .PARAMETER ClipAt
      The longest correction allowed, over all weights together (gradient clipping). 0 means no limit.
    .PARAMETER Start
      Xavier fits the starting weights to the size of the layers. He uses a range made for ReLU.
      Zero shows why the start has to be random.
    .EXAMPLE
      New-PSNeuronNetwork -Inputs 2 -Hidden 4 -Outputs 1 -LearningRate 0.5 -Seed 1
    .EXAMPLE
      New-PSNeuronNetwork -Inputs 2 -Hidden 10, 10 -Outputs 1 -Activation GELU -Method Adam -LearningRate 0.005
    #>
    [CmdletBinding()]
    [OutputType('PSNeuron.FastNetwork')]
    param(
        [Parameter(Mandatory)] [ValidateRange(1, 100000)] [int]$Inputs,
        [ValidateRange(1, 100000)] [int[]]$Hidden = @(),
        [Parameter(Mandatory)] [ValidateRange(1, 100000)] [int]$Outputs,
        [ValidateSet('Sigmoid', 'tanh', 'ReLU', 'Leaky ReLU', 'GELU')] [string]$Activation = 'Sigmoid',
        [ValidateSet('Sigmoid', 'ReLU', 'tanh', 'Linear', 'Softmax')] [string]$OutputActivation = 'Sigmoid',
        [ValidateRange(0.000001, 100)] [float]$LearningRate = 0.1,
        [int]$Seed = (Get-Random),
        [ValidateSet('Plain', 'Momentum', 'Adam')] [string]$Method = 'Plain',
        [ValidateRange(0, 1000000)] [int]$BatchSize = 1,
        [ValidateSet('Steady', 'Cosine', 'Warmup')] [string]$Schedule = 'Steady',
        [ValidateRange(1, 100000000)] [int]$ScheduleEpochs = 100,
        [ValidateRange(0.0, 1.0)] [float]$WeightDecay = 0,
        [ValidateRange(0.0, 0.9)] [float]$Dropout = 0,
        [ValidateRange(0.0, 1000000.0)] [float]$ClipAt = 0,
        [ValidateSet('Xavier', 'He', 'Zero')] [string]$Start = 'Xavier'
    )
    $sizes = [int[]](@($Inputs) + @($Hidden) + @($Outputs))
    $net = [PSNeuron.FastNetwork]::new($sizes, $Activation, $OutputActivation, $LearningRate, $Seed)
    $net.UseOptions([PSNeuron.TrainingOptions]@{
            Method = $Method; BatchSize = $BatchSize; Schedule = $Schedule; ScheduleEpochs = $ScheduleEpochs
            WeightDecay = $WeightDecay; Dropout = $Dropout; ClipAt = $ClipAt; Start = $Start
        })
    if ($Start -ne 'Xavier') { $net.Reset($Seed) }
    $net
}

function New-PSNeuronDataset {
    <#
    .SYNOPSIS
      Builds training data from rows that hold the inputs followed by the answers.
    .EXAMPLE
      New-PSNeuronDataset -Rows (Get-PSNeuronXorData) -InputCount 2
    #>
    [CmdletBinding()]
    [OutputType('PSNeuron.Dataset')]
    param(
        [Parameter(Mandatory)] [object[]]$Rows,
        [Parameter(Mandatory)] [ValidateRange(1, 100000)] [int]$InputCount
    )
    $x = [float[][]]::new($Rows.Count)
    $y = [float[][]]::new($Rows.Count)
    for ($r = 0; $r -lt $Rows.Count; $r++) {
        $row = [float[]]$Rows[$r]
        if ($row.Count -le $InputCount) { throw "Row $r has $($row.Count) values, so there is no answer after its $InputCount inputs." }
        $x[$r] = $row[0..($InputCount - 1)]
        $y[$r] = $row[$InputCount..($row.Count - 1)]
    }
    [PSNeuron.Dataset]::new($x, $y)
}

function Invoke-PSNeuronTraining {
    <#
    .SYNOPSIS
      Trains a network and reports how it went.
    .PARAMETER ValidationData
      Rows the network does not learn from. With them, the best weights seen are kept.
    .PARAMETER Patience
      Stop after this many epochs without improvement on the validation data. 0 means never.
    .PARAMETER Engine
      Fast is the C# engine. PowerShell is the readable one: same results, far slower. It only takes
      plain steps, one example at a time.
    .EXAMPLE
      Invoke-PSNeuronTraining $net $data -Epochs 2000
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)] [PSNeuron.FastNetwork]$Network,
        [Parameter(Mandatory, Position = 1)] [PSNeuron.Dataset]$Data,
        [ValidateRange(1, 100000000)] [int]$Epochs = 100,
        [PSNeuron.Dataset]$ValidationData,
        [ValidateRange(0, 100000000)] [int]$Patience = 0,
        [ValidateSet('Fast', 'PowerShell')] [string]$Engine = 'Fast'
    )
    if ($Engine -eq 'PowerShell' -and -not $Network.GetOptions().IsPlain) { throw 'The PowerShell engine only takes plain steps. Use the Fast engine for Momentum, Adam and the other training options.' }
    if ($Patience -and -not $ValidationData) { throw '-Patience needs -ValidationData to measure improvement on.' }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $done = 0
    if ($Engine -eq 'Fast' -and -not $ValidationData) {
        $done = $Network.TrainFor($Data, $Epochs, [double]::MaxValue)
    }
    else {
        $classic = if ($Engine -eq 'PowerShell') { ConvertTo-PSNeuronClassic $Network }
        $best = [double]::MaxValue
        $bestWeights = $null
        $stale = 0
        while ($done -lt $Epochs) {
            if ($classic) {
                foreach ($r in (0..($Data.Count - 1) | Get-Random -Shuffle)) { $classic.TrainSample($Data.Inputs[$r], $Data.Targets[$r]) }
                Copy-PSNeuronClassicWeight -From $classic -To $Network
                $Network.RecordEpoch($Network.Loss($Data))
            }
            else { $null = $Network.TrainEpoch($Data) }
            $done++
            if (-not $ValidationData) { continue }
            $loss = $Network.Loss($ValidationData)
            if ($loss -lt $best) { $best = $loss; $bestWeights = $Network.CloneWeights(); $stale = 0 }
            else { $stale++ }
            if ($Patience -and $stale -ge $Patience) { break }
        }
        if ($bestWeights) { $Network.RestoreWeights($bestWeights) }
    }
    $clock.Stop()
    [pscustomobject]@{
        Epochs         = $done
        Loss           = $Network.Loss($Data)
        ValidationLoss = if ($ValidationData) { $Network.Loss($ValidationData) }
        Seconds        = [math]::Round($clock.Elapsed.TotalSeconds, 3)
    }
}

function Get-PSNeuronPrediction {
    <#
    .SYNOPSIS
      Asks a network for its answer to one row of inputs.
    .EXAMPLE
      Get-PSNeuronPrediction $net 0, 1
    #>
    [CmdletBinding()]
    [OutputType([float[]])]
    param(
        [Parameter(Mandatory, Position = 0)] [PSNeuron.FastNetwork]$Network,
        [Parameter(Mandatory, Position = 1)] [float[]]$InputValues
    )
    $Network.Predict($InputValues)
}

function Measure-PSNeuronNetwork {
    <#
    .SYNOPSIS
      Measures loss and accuracy on a dataset. Accuracy only means something for yes/no or class answers.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)] [PSNeuron.FastNetwork]$Network,
        [Parameter(Mandatory, Position = 1)] [PSNeuron.Dataset]$Data
    )
    [pscustomobject]@{ Rows = $Data.Count; Loss = $Network.Loss($Data); Accuracy = $Network.Accuracy($Data) }
}

function Export-PSNeuronNetwork {
    <#
    .SYNOPSIS
      Saves a network to a JSON file.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)] [PSNeuron.FastNetwork]$Network,
        [Parameter(Mandatory, Position = 1)] [string]$Path
    )
    $o = $Network.GetOptions()
    $saved = [ordered]@{
        format           = 'PSNeuron'
        version          = 1
        sizes            = $Network.GetSizes()
        activation       = $Network.Activation
        outputActivation = $Network.OutputActivation
        learningRate     = $Network.LearningRate
        weights          = $Network.CloneWeights()
    }
    # Only when there is something to say, so that ordinary files stay as they were.
    if ($o.Key -ne [PSNeuron.TrainingOptions]::new().Key) {
        $saved.training = [ordered]@{ method = $o.Method; batchSize = $o.BatchSize; schedule = $o.Schedule; scheduleEpochs = $o.ScheduleEpochs; weightDecay = $o.WeightDecay; dropout = $o.Dropout; clipAt = $o.ClipAt; start = $o.Start }
    }
    $saved | ConvertTo-Json -Depth 4 -Compress | Set-Content -LiteralPath $Path -Encoding utf8
}

function Import-PSNeuronNetwork {
    <#
    .SYNOPSIS
      Loads a network saved by Export-PSNeuronNetwork.
    #>
    [CmdletBinding()]
    [OutputType('PSNeuron.FastNetwork')]
    param([Parameter(Mandatory, Position = 0)] [string]$Path)
    $saved = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    if ($saved.format -ne 'PSNeuron' -or $saved.version -ne 1) { throw "$Path is not a PSNeuron network file." }
    $net = [PSNeuron.FastNetwork]::new([int[]]$saved.sizes, $saved.activation, $saved.outputActivation, [float]$saved.learningRate, 0)
    $weights = [float[][]]::new($saved.weights.Count)
    for ($l = 0; $l -lt $weights.Count; $l++) { $weights[$l] = [float[]]$saved.weights[$l] }
    $net.RestoreWeights($weights)
    if ($t = $saved.training) {
        $net.UseOptions([PSNeuron.TrainingOptions]@{ Method = $t.method; BatchSize = $t.batchSize; Schedule = $t.schedule; ScheduleEpochs = $t.scheduleEpochs; WeightDecay = $t.weightDecay; Dropout = $t.dropout; ClipAt = $t.clipAt; Start = $t.start })
    }
    $net
}

function ConvertTo-PSNeuronClassic {
    <#
    .SYNOPSIS
      Copies a network into the readable PowerShell engine, so you can step through it neuron by neuron.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory, Position = 0)] [PSNeuron.FastNetwork]$Network)
    $sizes = $Network.GetSizes()
    $classic = [NeuralNetwork]::new([int[]]$sizes[1..($sizes.Count - 1)], $Network.LearningRate, $sizes[0], $Network.Activation, $Network.OutputActivation)
    for ($l = 0; $l -lt $Network.LayerCount; $l++) {
        for ($n = 0; $n -lt $sizes[$l + 1]; $n++) { $classic.SetNeuronWeights($l, $n, $Network.GetNeuronWeights($l, $n)) }
    }
    $classic
}

function Copy-PSNeuronClassicWeight {
    # Copies weights from the readable engine back into a fast network of the same shape.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $From, [Parameter(Mandatory)] [PSNeuron.FastNetwork]$To)
    $sizes = $To.GetSizes()
    for ($l = 0; $l -lt $To.LayerCount; $l++) {
        for ($n = 0; $n -lt $sizes[$l + 1]; $n++) { $To.SetNeuronWeights($l, $n, $From.GetNeuronWeights($l, $n)) }
    }
}
