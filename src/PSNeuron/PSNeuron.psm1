# PSNeuron: small neural networks you can build, train and look inside from PowerShell.

$ErrorActionPreference = 'Stop'

# Compiled at import, so there is nothing to install. Without '-optimize+' it runs several times slower.
if (-not ('PSNeuron.FastNetwork' -as [type])) {
    Add-Type -Path (Get-ChildItem (Join-Path $PSScriptRoot 'Engine' '*.cs')).FullName -CompilerOptions '-optimize+' -IgnoreWarnings
}
. (Join-Path $PSScriptRoot 'Classic' 'NeuralNetwork.ps1')
. (Join-Path $PSScriptRoot 'Data.ps1')
. (Join-Path $PSScriptRoot 'Forecast.ps1')
. (Join-Path $PSScriptRoot 'Advice.ps1')
. (Join-Path $PSScriptRoot 'Compare.ps1')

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
    .EXAMPLE
      New-PSNeuronNetwork -Inputs 2 -Hidden 4 -Outputs 1 -LearningRate 0.5 -Seed 1
    #>
    [CmdletBinding()]
    [OutputType('PSNeuron.FastNetwork')]
    param(
        [Parameter(Mandatory)] [ValidateRange(1, 100000)] [int]$Inputs,
        [ValidateRange(1, 100000)] [int[]]$Hidden = @(),
        [Parameter(Mandatory)] [ValidateRange(1, 100000)] [int]$Outputs,
        [ValidateSet('Sigmoid', 'ReLU', 'tanh')] [string]$Activation = 'Sigmoid',
        [ValidateSet('Sigmoid', 'ReLU', 'tanh', 'Linear', 'Softmax')] [string]$OutputActivation = 'Sigmoid',
        [ValidateRange(0.000001, 100)] [float]$LearningRate = 0.1,
        [int]$Seed = (Get-Random)
    )
    $sizes = [int[]](@($Inputs) + @($Hidden) + @($Outputs))
    [PSNeuron.FastNetwork]::new($sizes, $Activation, $OutputActivation, $LearningRate, $Seed)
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
      Fast is the C# engine. PowerShell is the readable one: same results, far slower.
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
    [ordered]@{
        format           = 'PSNeuron'
        version          = 1
        sizes            = $Network.GetSizes()
        activation       = $Network.Activation
        outputActivation = $Network.OutputActivation
        learningRate     = $Network.LearningRate
        weights          = $Network.CloneWeights()
    } | ConvertTo-Json -Depth 4 -Compress | Set-Content -LiteralPath $Path -Encoding utf8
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
