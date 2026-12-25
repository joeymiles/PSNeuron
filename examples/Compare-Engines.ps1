# Trains the same network on the same digits with both engines and compares the time.
Import-Module (Join-Path $PSScriptRoot '..' 'src' 'PSNeuron' 'PSNeuron.psd1')

$few = (Import-PSNeuronDigit).Train.Slice(0, 200)
$param = @{ Inputs = 64; Hidden = 24; Outputs = 10; Activation = 'tanh'; OutputActivation = 'Softmax'; LearningRate = 0.02; Seed = 1 }
$null = Invoke-PSNeuronTraining (New-PSNeuronNetwork @param) $few -Epochs 200   # lets .NET finish optimizing first

$slow = Invoke-PSNeuronTraining (New-PSNeuronNetwork @param) $few -Epochs 2 -Engine PowerShell
$fast = Invoke-PSNeuronTraining (New-PSNeuronNetwork @param) $few -Epochs 500
$slowEpoch = 1000 * $slow.Seconds / 2
$fastEpoch = 1000 * $fast.Seconds / 500
'PowerShell engine: {0,10:N2} ms per epoch' -f $slowEpoch
'C# engine:         {0,10:N2} ms per epoch' -f $fastEpoch
'C# is about {0:N0} times faster' -f ($slowEpoch / $fastEpoch)
