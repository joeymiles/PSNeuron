# The readable engine: a plain feed-forward network, one small PowerShell class per idea.
#
#   Neuron        - holds weights, makes a guess, and learns from its share of the blame
#   NeuralNetwork - lines neurons up in layers and runs the training loop
#
# Engine/FastNetwork.cs does the same arithmetic in C#. The tests check that the two agree.

function Get-PSNeuronActivationName {
    param([string]$Name, [switch]$Output)
    switch ("$Name".Trim()) {
        'sigmoid' { return 'Sigmoid' }
        'relu' { return 'ReLU' }
        'tanh' { return 'tanh' }
        { $_ -in 'leaky relu', 'leakyrelu' } { if (-not $Output) { return 'Leaky ReLU' } }
        'gelu' { if (-not $Output) { return 'GELU' } }
        'linear' { if ($Output) { return 'Linear' } }
        'softmax' { if ($Output) { return 'Softmax' } }
    }
    $allowed = $Output ? 'Sigmoid, ReLU, tanh, Linear or Softmax' : 'Sigmoid, ReLU, tanh, Leaky ReLU or GELU'
    throw "Unsupported activation function: $Name (use $allowed)"
}

class Neuron {
    [int]     hidden $NumberOfInputs
    [float[]] hidden $Weights
    [Neuron[]] hidden $InputNeurons
    [bool]    hidden $IsInput
    # Every neuron it feeds sends some of the blame back. This is the sum so far.
    [double]  hidden $Blame
    [float]   hidden $LearningRate
    [string]  hidden $ActivationFunction
    [float]   hidden $LastZ

    [float]   $Value

    Neuron(
        [Neuron[]]$InputNeurons,
        [int]$NumberOfInputs,
        [float]$LearningRate,
        [string]$ActivationFunction = "Sigmoid"
    ) {
        $this.InputNeurons = $InputNeurons
        $this.NumberOfInputs = $NumberOfInputs
        $this.Value = 0.0
        $this.Blame = 0.0
        $this.LearningRate = $LearningRate
        $this.ActivationFunction = $ActivationFunction
        $this.IsInput = (-not $InputNeurons) -or ($InputNeurons.Count -eq 0)

        # Initialize weights (including bias)
        $this.Weights = [float[]]::new($NumberOfInputs + 1)
        for ($i = 0; $i -lt $this.Weights.Count; $i++) {
            # Random uniform in [-1, 1)
            $this.Weights[$i] = Get-Random -Minimum -1.0 -Maximum 1.0
        }
    }

    [float[]] GetWeights() { return [float[]]@($this.Weights) }

    SetWeights([float[]]$NewWeights) {
        if ($null -eq $NewWeights -or $NewWeights.Count -ne $this.Weights.Count) {
            throw "Weight count must be $($this.Weights.Count) (inputs + bias)."
        }
        for ($i = 0; $i -lt $NewWeights.Count; $i++) {
            $this.Weights[$i] = [float]$NewWeights[$i]
        }
    }

    [float] GetBias() { return $this.Weights[$this.NumberOfInputs] }

    SetBias([float]$Bias) { $this.Weights[$this.NumberOfInputs] = $Bias }

    [float] GetWeight([int]$Index) {
        if ($Index -lt 0 -or $Index -ge $this.Weights.Count) {
            throw "Weight index out of range: $Index"
        }
        return $this.Weights[$Index]
    }

    SetWeight([int]$Index, [float]$Value) {
        if ($Index -lt 0 -or $Index -ge $this.Weights.Count) {
            throw "Weight index out of range: $Index"
        }
        $this.Weights[$Index] = $Value
    }

    [float] GetActivation() { return $this.Value }

    [string] GetActivationFunction() { return $this.ActivationFunction }

    SetActivationFunction([string]$Name) {
        # A neuron doesn't know which layer it is in, so it takes every curve there is.
        $this.ActivationFunction = if ($Name -in 'Leaky ReLU', 'LeakyReLU', 'GELU') { Get-PSNeuronActivationName $Name } else { Get-PSNeuronActivationName $Name -Output }
    }

    [float] GetLearningRate() { return $this.LearningRate }

    SetLearningRate([float]$Rate) { $this.LearningRate = $Rate }

    [int] GetInputCount() { return $this.NumberOfInputs }

    hidden [float] ApplyActivation([float]$z) {
        switch ($this.ActivationFunction) {
            "Sigmoid" { return [float](1.0 / (1.0 + [math]::Exp(-$z))) }
            "ReLU" { return [float]([math]::Max(0.0, $z)) }
            "tanh" { return [float]([math]::Tanh($z)) }
            "Leaky ReLU" { return [float](($z -lt 0) ? 0.01 * $z : $z) }
            # The sum times the share of a bell curve that lies below it, in a close approximation.
            "GELU" { return [float](0.5 * $z * (1.0 + [math]::Tanh([math]::Sqrt(2 / [math]::PI) * ($z + 0.044715 * $z * $z * $z)))) }
            # Softmax needs the whole layer, so NeuralNetwork.GetOutput finishes that one.
            { $_ -in "Linear", "Softmax" } { return $z }
            default {
                throw "Unsupported activation function: $($this.ActivationFunction)"
            }
        }
        return 0.0 # Fallback return to satisfy all code paths
    }

    [float] GetOutput([float[]]$InputValues) {
        if ($InputValues.Count -ne $this.NumberOfInputs) {
            throw "Input feature count does not match the expected number of inputs ($($this.NumberOfInputs))."
        }
        # A local name for the weights: looking up $this.Weights in every round would take most of the time.
        $w = $this.Weights
        $count = $this.NumberOfInputs
        $z = 0.0
        for ($i = 0; $i -lt $count; $i++) { $z += $w[$i] * $InputValues[$i] }
        $z += $w[$count]  # bias
        $this.LastZ = $z
        $this.Value = $this.ApplyActivation($z)
        return $this.Value
    }

    [float] GetOutput() {
        $w = $this.Weights
        $from = $this.InputNeurons
        $count = $this.NumberOfInputs
        $z = 0.0
        for ($i = 0; $i -lt $count; $i++) { $z += $w[$i] * $from[$i].Value }
        $z += $w[$count]  # bias
        $this.LastZ = $z
        $this.Value = $this.ApplyActivation($z)
        return $this.Value
    }

    [float] GetDerivative() {
        switch ($this.ActivationFunction) {
            "Sigmoid" { return $this.Value * (1.0 - $this.Value) }
            "ReLU" { return ($this.LastZ -gt 0.0) ? 1.0 : 0.0 }
            "tanh" { return 1.0 - ($this.Value * $this.Value) }
            "Leaky ReLU" { return ($this.LastZ -gt 0.0) ? 1.0 : 0.01 }
            "GELU" {
                $z = [double]$this.LastZ; $c = [math]::Sqrt(2 / [math]::PI)
                $t = [math]::Tanh($c * ($z + 0.044715 * $z * $z * $z))
                return 0.5 * (1.0 + $t) + 0.5 * $z * (1.0 - $t * $t) * $c * (1.0 + 0.134145 * $z * $z)
            }
            { $_ -in "Linear", "Softmax" } { return 1.0 }
            default {
                throw "Unsupported activation function: $($this.ActivationFunction)"
            }
        }
        return 0.0 # Fallback return to satisfy all code paths
    }

    [float] GetError([float]$target) {
        return ($this.Value - $target) * $this.GetDerivative()
    }

    # Moves each weight against its share of the mistake. An input at 0 had no part in it.
    hidden LearnFrom([float[]]$NetworkInputs, [float]$err) {
        $w = $this.Weights
        $rate = $this.LearningRate
        $count = $this.NumberOfInputs
        for ($i = 0; $i -lt $count; $i++) {
            if ($NetworkInputs[$i]) { $w[$i] -= $NetworkInputs[$i] * $err * $rate }
        }
        $w[$count] -= $err * $rate  # bias
    }

    # The same, and passes the blame back to the neurons it listens to.
    hidden LearnFrom([Neuron[]]$from, [float]$err) {
        $w = $this.Weights
        $rate = $this.LearningRate
        $count = $this.NumberOfInputs
        for ($i = 0; $i -lt $count; $i++) {
            $from[$i].Blame += $err * $w[$i]
            $w[$i] -= $from[$i].Value * $err * $rate
        }
        $w[$count] -= $err * $rate  # bias
    }

    # Output neuron of a network with no hidden layer: learns straight from the inputs.
    backPropagate([float]$target, [float[]]$NetworkInputs) {
        $err = $this.GetError($target)
        $this.LearnFrom($NetworkInputs, $err)
    }

    backPropagate([float]$target) {
        $err = $this.GetError($target)
        $this.LearnFrom($this.InputNeurons, $err)
    }

    [float] GetError() {
        $sum = $this.Blame
        $this.Blame = 0.0
        return $sum * $this.GetDerivative()
    }

    backPropagate() {
        $err = $this.GetError()
        $this.LearnFrom($this.InputNeurons, $err)
    }

    backPropagate([float[]]$NetworkInputs) {
        $err = $this.GetError()
        $this.LearnFrom($NetworkInputs, $err)
    }
}

class NeuralNetwork {
    [Neuron[][]] hidden $Network
    [int]        hidden $InputFeatureCount
    [float]      hidden $LearningRate
    [string]     hidden $ActivationFunction
    [string]     hidden $OutputActivationFunction
    [int[]]      hidden $Layout
    # One loss value per finished epoch
    [System.Collections.Generic.List[float]] $LossHistory

    NeuralNetwork (
        [int[]]$NetworkLayout,
        [float]$LearningRate,
        [int] $InputFeatureCount
    ) {
        $this.InitNetwork($NetworkLayout, $LearningRate, $InputFeatureCount, "Sigmoid", "Sigmoid")
    }

    NeuralNetwork (
        [int[]]$NetworkLayout,
        [float]$LearningRate,
        [int] $InputFeatureCount,
        [string]$ActivationFunction
    ) {
        $this.InitNetwork($NetworkLayout, $LearningRate, $InputFeatureCount, $ActivationFunction, $ActivationFunction)
    }

    NeuralNetwork (
        [int[]]$NetworkLayout,
        [float]$LearningRate,
        [int] $InputFeatureCount,
        [string]$ActivationFunction,
        [string]$OutputActivationFunction
    ) {
        $this.InitNetwork($NetworkLayout, $LearningRate, $InputFeatureCount, $ActivationFunction, $OutputActivationFunction)
    }

    hidden InitNetwork(
        [int[]]$NetworkLayout,
        [float]$LearningRate,
        [int]$InputFeatureCount,
        [string]$ActivationFunction,
        [string]$OutputActivationFunction
    ) {
        $act = Get-PSNeuronActivationName $ActivationFunction
        $outAct = Get-PSNeuronActivationName $OutputActivationFunction -Output
        $this.Network = @()
        $this.InputFeatureCount = $InputFeatureCount
        $this.LearningRate = [float]$LearningRate
        $this.ActivationFunction = $act
        $this.OutputActivationFunction = $outAct
        $this.Layout = [int[]]@($NetworkLayout)
        $this.LossHistory = [System.Collections.Generic.List[float]]::new()

        for ($i = 0; $i -lt $NetworkLayout.Count; $i++) {
            $layer = @()
            $layerAct = ($i -eq $NetworkLayout.Count - 1) ? $outAct : $act
            for ($n = 0; $n -lt $NetworkLayout[$i]; $n++) {
                if ($i -eq 0) {
                    $layer += [Neuron]::new([Neuron[]]@(), $this.InputFeatureCount, [float]$LearningRate, $layerAct)
                }
                else {
                    $layer += [Neuron]::new([Neuron[]]$this.Network[$i - 1], $NetworkLayout[$i - 1], [float]$LearningRate, $layerAct)
                }
            }
            $this.Network += , $layer
        }
    }

    [Neuron[][]] GetNetwork() { return $this.Network }

    [int[]] GetLayout() { return [int[]]@($this.Layout) }

    [int] GetInputFeatureCount() { return $this.InputFeatureCount }

    [float] GetLearningRate() { return $this.LearningRate }

    SetLearningRate([float]$Rate) {
        $this.LearningRate = [float]$Rate
        foreach ($layer in $this.Network) {
            foreach ($neuron in $layer) {
                $neuron.SetLearningRate([float]$Rate)
            }
        }
    }

    [string] GetActivationFunction() { return $this.ActivationFunction }

    # Changes the hidden layers. The output layer keeps its own function.
    SetActivationFunction([string]$Name) {
        $this.ActivationFunction = Get-PSNeuronActivationName $Name
        for ($i = 0; $i -lt $this.Network.Count - 1; $i++) {
            foreach ($neuron in $this.Network[$i]) { $neuron.SetActivationFunction($this.ActivationFunction) }
        }
    }

    [string] GetOutputActivationFunction() { return $this.OutputActivationFunction }

    SetOutputActivationFunction([string]$Name) {
        $this.OutputActivationFunction = Get-PSNeuronActivationName $Name -Output
        foreach ($neuron in $this.Network[-1]) { $neuron.SetActivationFunction($this.OutputActivationFunction) }
    }

    [float[]] GetActivations([int]$LayerIndex) {
        $layer = $this.Network[$LayerIndex]
        $vals = [float[]]::new($layer.Count)
        for ($i = 0; $i -lt $layer.Count; $i++) { $vals[$i] = $layer[$i].Value }
        return $vals
    }

    [float[]] GetAllActivations() {
        $list = [System.Collections.Generic.List[float]]::new()
        foreach ($layer in $this.Network) {
            foreach ($neuron in $layer) { [void]$list.Add($neuron.Value) }
        }
        return $list.ToArray()
    }

    [float[]] GetLossHistoryArray() {
        if ($null -eq $this.LossHistory) { return [float[]]@() }
        return $this.LossHistory.ToArray()
    }

    ClearLossHistory() {
        if ($null -eq $this.LossHistory) {
            $this.LossHistory = [System.Collections.Generic.List[float]]::new()
        }
        else {
            $this.LossHistory.Clear()
        }
    }

    AppendLoss([float]$Loss) {
        if ($null -eq $this.LossHistory) {
            $this.LossHistory = [System.Collections.Generic.List[float]]::new()
        }
        [void]$this.LossHistory.Add([float]$Loss)
    }

    [Neuron] GetNeuron([int]$LayerIndex, [int]$NeuronIndex) {
        return $this.Network[$LayerIndex][$NeuronIndex]
    }

    [float[]] GetNeuronWeights([int]$LayerIndex, [int]$NeuronIndex) {
        return $this.Network[$LayerIndex][$NeuronIndex].GetWeights()
    }

    SetNeuronWeights([int]$LayerIndex, [int]$NeuronIndex, [float[]]$Weights) {
        $this.Network[$LayerIndex][$NeuronIndex].SetWeights($Weights)
    }

    [float[]] GetOutput([float[]]$InputValues) {
        $output = [float[]]::new($this.Network[-1].Count)
        for ($i = 0; $i -lt $this.Network.Count; $i++) {
            $layer = $this.Network[$i]
            if ($i -eq 0) {
                foreach ($neuron in $layer) { $null = $neuron.GetOutput($InputValues) }
            }
            else {
                foreach ($neuron in $layer) { $null = $neuron.GetOutput() }
            }
            if ($i -eq $this.Network.Count - 1) {
                if ($this.OutputActivationFunction -eq 'Softmax') { $this.ApplySoftmax($layer) }
                for ($n = 0; $n -lt $layer.Count; $n++) { $output[$n] = $layer[$n].Value }
            }
        }
        return $output
    }

    # Turns the output layer into shares that add up to 1.
    hidden ApplySoftmax([Neuron[]]$layer) {
        $max = $layer[0].Value
        foreach ($neuron in $layer) { if ($neuron.Value -gt $max) { $max = $neuron.Value } }
        $sum = 0.0
        foreach ($neuron in $layer) { $neuron.Value = [math]::Exp($neuron.Value - $max); $sum += $neuron.Value }
        foreach ($neuron in $layer) { $neuron.Value /= $sum }
    }

    # Rows are inputs followed by targets.
    hidden [float[]] InputsOf([float[]]$row) { return $row[0..($this.InputFeatureCount - 1)] }
    hidden [float[]] TargetsOf([float[]]$row) { return $row[$this.InputFeatureCount..($row.Count - 1)] }

    [float] CalculateLoss ([float[][]]$ValidationData) {
        $totalLoss = 0.0
        foreach ($row in $ValidationData) {
            $null = $this.GetOutput($this.InputsOf($row))
            $totalLoss += $this.CalculateSampleLoss($this.TargetsOf($row))
        }
        return $totalLoss / [math]::Max(1, $ValidationData.Count)
    }

    # Mean squared error, or cross-entropy when the output is Softmax.
    [float] CalculateSampleLoss ([float[]]$targetValues) {
        $outputLayer = $this.Network[-1]
        $loss = 0.0
        if ($this.OutputActivationFunction -eq 'Softmax') {
            for ($j = 0; $j -lt $outputLayer.Count; $j++) {
                $loss -= $targetValues[$j] * [math]::Log([math]::Max(1e-12, $outputLayer[$j].Value))
            }
            return $loss
        }
        for ($j = 0; $j -lt $outputLayer.Count; $j++) {
            $loss += [math]::Pow($outputLayer[$j].Value - $targetValues[$j], 2)
        }
        return $loss / $outputLayer.Count
    }

    [array[]] CloneWeights() {
        $clonedWeights = @()
        foreach ($layer in $this.Network) {
            $clonedLayer = @()
            foreach ($neuron in $layer) { $clonedLayer += , $neuron.Weights.Clone() }
            $clonedWeights += , $clonedLayer
        }
        return $clonedWeights
    }

    RestoreWeights([array[]]$clonedWeights) {
        for ($i = 0; $i -lt $this.Network.Count; $i++) {
            for ($j = 0; $j -lt $this.Network[$i].Count; $j++) {
                $this.Network[$i][$j].Weights = $clonedWeights[$i][$j].Clone()
            }
        }
    }

    TrainNeuron ([float[]]$InputValues, [float[]]$TargetValues) {
        $null = $this.GetOutput($InputValues)
        for ($i = $this.Network.Count - 1; $i -ge 0; $i--) {
            $layer = $this.Network[$i]
            for ($n = 0; $n -lt $layer.Count; $n++) {
                if ($this.Network.Count -eq 1) {
                    $layer[$n].backPropagate($TargetValues[$n], $InputValues)
                }
                elseif ($i -eq $this.Network.Count - 1) {
                    $layer[$n].backPropagate($TargetValues[$n])
                }
                elseif ($i -eq 0) {
                    $layer[$n].backPropagate($InputValues)
                }
                else {
                    $layer[$n].backPropagate()
                }
            }
        }
    }

    # The same thing under a clearer name
    TrainSample ([float[]]$InputValues, [float[]]$TargetValues) {
        $this.TrainNeuron($InputValues, $TargetValues)
    }

    # One epoch of SGD over TrainingData; appends mean loss on LossData (or TrainingData) to LossHistory.
    [float] TrainEpoch ([float[][]]$TrainingData, [float[][]]$LossData) {
        $TrainingSet = $TrainingData | Sort-Object { Get-Random }
        foreach ($row in $TrainingSet) {
            $this.TrainNeuron($this.InputsOf($row), $this.TargetsOf($row))
        }
        $eval = if ($null -ne $LossData -and $LossData.Count -gt 0) { $LossData } else { $TrainingData }
        $loss = $this.CalculateLoss($eval)
        $this.AppendLoss($loss)
        return $loss
    }

    [float] TrainEpoch ([float[][]]$TrainingData) {
        return $this.TrainEpoch($TrainingData, $TrainingData)
    }

    TrainNetwork ([float[][]]$TrainingData, [int]$Epochs, [float[][]]$ValidationData, [int]$EarlyStoppingThreshold) {
        $bestWeights = $this.CloneWeights()
        $bestValidationLoss = [double]::MaxValue
        $noImprovement = 0

        for ($i = 1; $i -le $Epochs; $i++) {
            # Shuffle training data
            $TrainingSet = $TrainingData | Sort-Object { Get-Random }

            foreach ($row in $TrainingSet) {
                $this.TrainNeuron($this.InputsOf($row), $this.TargetsOf($row))
            }

            # Validation / early stopping
            $validationLoss = $this.CalculateLoss($ValidationData)
            $this.AppendLoss([float]$validationLoss)
            if ($validationLoss -lt $bestValidationLoss) {
                $bestValidationLoss = $validationLoss
                $bestWeights = $this.CloneWeights()
                $noImprovement = 0
            }
            else {
                $noImprovement++
            }

            if ($noImprovement -ge $EarlyStoppingThreshold) {
                Write-Verbose "Stopped early at epoch ${i}: no improvement for $EarlyStoppingThreshold epochs."
                break
            }
        }
        # Keep the best weights seen, whether training stopped early or ran out of epochs.
        $this.RestoreWeights($bestWeights)
    }
}
