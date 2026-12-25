# The smallest useful network: learn XOR, then ask it all four questions.
Import-Module (Join-Path $PSScriptRoot '..' 'src' 'PSNeuron' 'PSNeuron.psd1')

$data = New-PSNeuronDataset -Rows (Get-PSNeuronXorData) -InputCount 2
$net = New-PSNeuronNetwork -Inputs 2 -Hidden 4 -Outputs 1 -LearningRate 0.5 -Seed 1
Invoke-PSNeuronTraining $net $data -Epochs 5000 | Format-List

foreach ($x in $data.Inputs) {
    '{0} xor {1} = {2:F3}' -f $x[0], $x[1], (Get-PSNeuronPrediction $net $x)[0]
}
