<#
.SYNOPSIS
  Learns from support reports with known causes, then finds the likely cause of a new one.
.EXAMPLE
  ./examples/Find-LikelyCause.ps1 'deploy@web01: Permission denied (publickey).'
.EXAMPLE
  ./examples/Find-LikelyCause.ps1 -Path my-tickets.csv 'The printer is offline again'
#>
param(
    [string]$Report = "Nobody can open the shop since midnight.`ncurl: (60) SSL certificate problem: certificate has expired",
    # A CSV with the columns Report and Cause, and optionally Fix. Without it, the sample reports are used.
    [string]$Path
)
Import-Module (Join-Path $PSScriptRoot '..' 'src' 'PSNeuron' 'PSNeuron.psd1')
$lesson = if ($Path) { Import-PSNeuronReport $Path } else { Import-PSNeuronReport }
$net = New-PSNeuronNetwork -Inputs $lesson.Names.Count -Hidden 12 -Outputs $lesson.Causes.Count -Activation tanh -OutputActivation Softmax -LearningRate 0.02 -Seed 1
$null = Invoke-PSNeuronTraining $net $lesson.Data -Epochs 60
'Learned from {0} reports. It gets {1:P0} of {2} others right.' -f $lesson.Learn.Count, $net.Accuracy($lesson.Test), $lesson.Tests.Count
Get-PSNeuronCause $net $lesson $Report | Format-List
