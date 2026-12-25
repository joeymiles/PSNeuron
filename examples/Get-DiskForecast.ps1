<#
.SYNOPSIS
  Estimates when a disk will be full from a CSV with one row per day, oldest first.
.EXAMPLE
  ./examples/Get-DiskForecast.ps1 -Path usage.csv -Column UsedGB -SizeGB 1000
#>
param(
    [string]$Path = (Join-Path $PSScriptRoot '..' 'data' 'disk-usage.csv'),
    [string]$Column = 'UsedGB',
    [double]$SizeGB = 500,
    [int]$Days = 180,
    [int]$TestDays = 28
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..' 'src' 'PSNeuron' 'PSNeuron.psd1')

$used = [double[]]@(Import-Csv -LiteralPath $Path | ForEach-Object { [double]::Parse($_.$Column, [cultureinfo]::InvariantCulture) })
if ($used.Count -lt $TestDays + 20) { throw "This needs at least $($TestDays + 20) days of data." }

# First check the method: hide the last days, forecast them, and see how far off it was.
$known = $used[0..($used.Count - $TestDays - 1)]
$trial = New-PSNeuronForecaster -Series $known
$null = Invoke-PSNeuronTraining $trial.Network $trial.Data -Epochs 400
$guess = Get-PSNeuronForecast $trial -Steps $TestDays
$miss = (0..($TestDays - 1) | ForEach-Object { [math]::Abs($guess[$_] - $used[$known.Count + $_]) } | Measure-Object -Average).Average
'Check: on the last {0} days, hidden during training, it was off by {1:F1} GB on average' -f $TestDays, $miss

# Then learn from everything and look ahead.
$forecaster = New-PSNeuronForecaster -Series $used
$null = Invoke-PSNeuronTraining $forecaster.Network $forecaster.Data -Epochs 400
$ahead = Get-PSNeuronForecast $forecaster -Steps $Days
$full = [array]::FindIndex($ahead, [Predicate[double]] { param($v) $v -ge $SizeGB })
'Now: {0:F1} GB of {1:F0} GB used' -f $used[-1], $SizeGB
if ($used[-1] -ge $SizeGB) { 'The disk is already full.' }
elseif ($full -ge 0) { "Forecast: full in about $($full + 1) days" }
else { "Forecast: not full within $Days days" }
