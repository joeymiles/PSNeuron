<#
.SYNOPSIS
  Learns to read handwritten digits, tests itself on digits it has never seen, and shows one it got wrong.
.PARAMETER SaveTo
  Saves the trained network to this JSON file, ready for Import-PSNeuronNetwork.
#>
param([int]$Epochs = 40, [string]$SaveTo)
Import-Module (Join-Path $PSScriptRoot '..' 'src' 'PSNeuron' 'PSNeuron.psd1')

$digits = Import-PSNeuronDigit
$net = New-PSNeuronNetwork -Inputs 64 -Hidden 24 -Outputs 10 -Activation tanh -OutputActivation Softmax -LearningRate 0.02 -Seed 1
$report = Invoke-PSNeuronTraining $net $digits.Train -Epochs $Epochs
'Trained on {0:N0} digits in {1:F1} seconds' -f $digits.Train.Count, $report.Seconds
'Read {0:P1} of {1} unseen digits correctly' -f (Measure-PSNeuronNetwork $net $digits.Test).Accuracy, $digits.Test.Count

for ($i = 0; $i -lt $digits.Test.Count; $i++) {
    $shares = Get-PSNeuronPrediction $net $digits.Test.Inputs[$i]
    $guess = [PSNeuron.FastNetwork]::Largest($shares)
    $answer = [PSNeuron.FastNetwork]::Largest($digits.Test.Targets[$i])
    if ($guess -eq $answer) { continue }
    "`nOne it got wrong. It said $guess, the answer is ${answer}:"
    for ($y = 0; $y -lt 8; $y++) {
        -join (0..7 | ForEach-Object { "$(' .:-=+*#%@'[[int][math]::Floor($digits.Test.Inputs[$i][$y * 8 + $_] * 9)])" * 2 })
    }
    break
}
if ($SaveTo) { Export-PSNeuronNetwork $net $SaveTo; "Saved to $SaveTo" }
