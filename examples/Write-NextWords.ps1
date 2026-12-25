<#
.SYNOPSIS
  Learns which word tends to follow the last few, then writes sentences of its own.
.EXAMPLE
  ./examples/Write-NextWords.ps1 -Start 'the server'
.EXAMPLE
  ./examples/Write-NextWords.ps1 -Path story.txt -Count 5
#>
param(
    [string]$Path = (Join-Path $PSScriptRoot '..' 'data' 'next-word.txt'),
    [string]$Start = '',
    [int]$Count = 3
)
Import-Module (Join-Path $PSScriptRoot '..' 'src' 'PSNeuron' 'PSNeuron.psd1')
$lesson = New-PSNeuronTextLesson (Get-Content -LiteralPath $Path) -LookBack 3
$net = New-PSNeuronNetwork -Inputs $lesson.Data.InputCount -Hidden 16 -Outputs $lesson.Names.Count -Activation tanh -OutputActivation Softmax -LearningRate 0.05
$null = Invoke-PSNeuronTraining $net $lesson.Data -Epochs 25
'It gets {0:P0} of the next words right in sentences it has never seen.' -f $net.Accuracy($lesson.Test)
$random = [Random]::new()
foreach ($i in 1..$Count) {
    $text = $Start
    foreach ($n in 1..15) {
        $choices = @(Get-PSNeuronNextWord $net $lesson $text -Top $lesson.Names.Count)
        $word = $choices[[PSNeuron.Words]::Pick([float[]]$choices.Share, 0.7, $random)].Word
        $text = if ($word -in '.', ',') { "$text$word" } else { "$text $word".Trim() }
        if ($word -eq '.') { break }
    }
    $text
}
