<#
.SYNOPSIS
  Trains a small network and four simpler methods on the same table, and shows which one does best.
.DESCRIPTION
  Every fifth row is kept back and never learned from. Those rows show what each method makes of
  something new, so go by the column Unseen.
  Without -Path it uses the sample support reports, which each have one of eight causes.
.PARAMETER Path
  A CSV with one row per example.
.PARAMETER Answer
  The column that holds the right answer, such as Healthy and Faulty.
.PARAMETER Column
  The columns to decide by. They have to hold numbers.
.EXAMPLE
  ./examples/Compare-Methods.ps1
.EXAMPLE
  ./examples/Compare-Methods.ps1 -Path servers.csv -Answer State -Column CPU, Memory, Requests
#>
param([string]$Path, [string]$Answer, [string[]]$Column, [ValidateRange(1, 100000)] [int]$Epochs = 100)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'src' 'PSNeuron' 'PSNeuron.psd1')

if ($Path) {
    if (-not $Answer -or -not $Column) { throw 'Name the column with the right answer with -Answer, and the columns to decide by with -Column.' }
    $table = @(Import-Csv -LiteralPath $Path)
    $names = @($table.$Answer | Sort-Object -Unique)
    if ($names.Count -lt 2 -or $table.Count -lt 20) { throw 'This needs at least 20 rows and two different answers.' }

    # In random order, in case the file is sorted by answer.
    $order = [int[]](0..($table.Count - 1)); [Random]::new(1).Shuffle($order)
    $table = $table[$order]

    # Scale every column to 0..1 so that none of them drowns out the rest.
    $rows = foreach ($r in $table) { , [float[]]::new($Column.Count) }
    for ($c = 0; $c -lt $Column.Count; $c++) {
        $values = [double[]]@($table | ForEach-Object { [double]::Parse("$($_.($Column[$c]))", [cultureinfo]::InvariantCulture) })
        $range = $values | Measure-Object -Minimum -Maximum
        $span = [math]::Max(1e-9, $range.Maximum - $range.Minimum)
        for ($r = 0; $r -lt $values.Count; $r++) { $rows[$r][$c] = ($values[$r] - $range.Minimum) / $span }
    }
    $targets = foreach ($r in $table) { $t = [float[]]::new($names.Count); $t[[array]::IndexOf($names, $r.$Answer)] = 1; , $t }
    $new = @(for ($r = 0; $r -lt $rows.Count; $r += 5) { $r })
    $known = @(for ($r = 0; $r -lt $rows.Count; $r++) { if ($r % 5) { $r } })
    $learn = [PSNeuron.Dataset]::new([float[][]]$rows[$known], [float[][]]$targets[$known])
    $test = [PSNeuron.Dataset]::new([float[][]]$rows[$new], [float[][]]$targets[$new])
}
else {
    $lesson = Import-PSNeuronReport
    $learn = $lesson.Data; $test = $lesson.Test; $names = $lesson.Causes
}

$net = New-PSNeuronNetwork -Inputs $learn.InputCount -Hidden 12 -Outputs $names.Count -OutputActivation Softmax -Method Adam -LearningRate 0.005 -Seed 1
$null = Invoke-PSNeuronTraining $net $learn -Epochs $Epochs

'Learned from {0} rows, tested on {1} others' -f $learn.Count, $test.Count
$results = Compare-PSNeuronMethod $learn -TestData $test -Network $net
$results | Format-Table Method, @{ n = 'Practice'; e = { '{0:P0}' -f $_.Practice }; a = 'Right' }, @{ n = 'Unseen'; e = { '{0:P0}' -f $_.Unseen }; a = 'Right' }

'How well the network does on each answer, on rows it never saw'
$share = { param($v) if ($null -eq $v) { 'none' } else { '{0:P0}' -f $v } }
Get-PSNeuronScore $net $test -Names $names |
    Format-Table Answer, Rows, @{ n = 'Precision'; e = { & $share $_.Precision }; a = 'Right' }, @{ n = 'Recall'; e = { & $share $_.Recall }; a = 'Right' }, @{ n = 'F1'; e = { & $share $_.F1 }; a = 'Right' }
