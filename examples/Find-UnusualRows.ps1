<#
.SYNOPSIS
  Finds the rows in a CSV that don't fit the pattern of the others.
.DESCRIPTION
  A network learns to squeeze each row through a few neurons and rebuild it. Rows it rebuilds
  badly break the usual pattern, even when each value looks normal on its own.
  Without -Path it uses made-up server readings with three faults hidden in them.
.EXAMPLE
  ./examples/Find-UnusualRows.ps1 -Path metrics.csv -Column CPU, Memory, Requests -Top 10
#>
param([string]$Path, [string[]]$Column, [ValidateRange(1, 1000)] [int]$Top = 5, [int]$Epochs = 300)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'src' 'PSNeuron' 'PSNeuron.psd1')

if ($Path) {
    $table = @(Import-Csv -LiteralPath $Path)
    if (-not $Column) { throw 'Name the columns to compare with -Column.' }
}
else {
    $Column = 'CPU', 'Memory', 'Disk', 'Network', 'Requests', 'ReplyTime'
    $random = [Random]::new(5)
    $rows = [Collections.Generic.List[object]]::new()
    foreach ($r in New-PSNeuronServerReading -Count 600 -Random $random) { $rows.Add($r) }
    $rows[120] = New-PSNeuronServerReading -Fault RunawayProcess -Random $random
    $rows[333] = New-PSNeuronServerReading -Fault SlowReplies -Random $random
    $rows[480] = New-PSNeuronServerReading -Fault RunawayProcess -Random $random
    $table = foreach ($r in $rows) { $o = [ordered]@{}; for ($c = 0; $c -lt 6; $c++) { $o[$Column[$c]] = [math]::Round($r[$c], 3) }; [pscustomobject]$o }
    'Looking for the faults hidden in data rows 121, 334 and 481'
}
if ($Column.Count -lt 2 -or $table.Count -lt 50) { throw 'This needs at least two columns and 50 rows.' }

# Scale every column to 0..1 so that none of them drowns out the rest.
$scaled = [float[][]]::new($table.Count)
for ($r = 0; $r -lt $table.Count; $r++) { $scaled[$r] = [float[]]::new($Column.Count) }
for ($c = 0; $c -lt $Column.Count; $c++) {
    $values = [double[]]@($table | ForEach-Object { [double]::Parse("$($_.($Column[$c]))", [cultureinfo]::InvariantCulture) })
    $range = $values | Measure-Object -Minimum -Maximum
    $span = [math]::Max(1e-9, $range.Maximum - $range.Minimum)
    for ($r = 0; $r -lt $values.Count; $r++) { $scaled[$r][$c] = ($values[$r] - $range.Minimum) / $span }
}

$data = [PSNeuron.Dataset]::new($scaled, $scaled)
$middle = [math]::Max(1, [int][math]::Floor($Column.Count / 3))
$net = New-PSNeuronNetwork -Inputs $Column.Count -Hidden 8, $middle, 8 -Outputs $Column.Count -Activation tanh -LearningRate 0.1 -Seed 1
$null = Invoke-PSNeuronTraining $net $data -Epochs $Epochs

$scores = for ($r = 0; $r -lt $table.Count; $r++) {
    [pscustomobject]@{ Row = $r + 1; Surprise = [math]::Round((Get-PSNeuronSurprise $net $scaled[$r]), 3) }
}
$scores | Sort-Object Surprise -Descending | Select-Object -First $Top | ForEach-Object {
    foreach ($name in $Column) { $_ | Add-Member $name $table[$_.Row - 1].$name }
    $_
} | Format-Table
