# Forecasting a series of numbers, such as disk space used per day.

function New-PSNeuronForecaster {
    <#
    .SYNOPSIS
      Prepares a series for forecasting: a network plus data that asks "given the last few
      changes, what is the next one?"
    .DESCRIPTION
      Learning the day-to-day changes, instead of the values, lets the forecast go above
      anything it has seen before.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [double[]]$Series,
        [ValidateRange(1, 365)] [int]$Window = 7,
        [ValidateRange(1, 1000)] [int]$Hidden = 8,
        [int]$Seed = 1
    )
    if ($Series.Count -lt $Window + 10) { throw "The series needs at least $($Window + 10) values for a window of $Window." }
    foreach ($v in $Series) { if (-not [double]::IsFinite($v)) { throw 'The series holds a value that is not a number.' } }
    $changes = [double[]]@(for ($i = 1; $i -lt $Series.Count; $i++) { $Series[$i] - $Series[$i - 1] })
    $mean = ($changes | Measure-Object -Average).Average
    $spread = [math]::Sqrt(($changes | ForEach-Object { ($_ - $mean) * ($_ - $mean) } | Measure-Object -Average).Average)
    if ($spread -lt 1e-9) { $spread = 1.0 }
    $scaled = [float[]]@($changes | ForEach-Object { ($_ - $mean) / $spread })
    $rows = for ($r = 0; $r + $Window -lt $scaled.Count; $r++) { , [float[]]$scaled[$r..($r + $Window)] }
    [pscustomobject]@{
        Series  = $Series
        Window  = $Window
        Mean    = $mean
        Spread  = $spread
        Recent  = [float[]]$scaled[($scaled.Count - $Window)..($scaled.Count - 1)]
        Data    = New-PSNeuronDataset -Rows @($rows) -InputCount $Window
        Network = New-PSNeuronNetwork -Inputs $Window -Hidden $Hidden -Outputs 1 -Activation tanh -OutputActivation Linear -LearningRate 0.01 -Seed $Seed
    }
}

function Get-PSNeuronForecast {
    <#
    .SYNOPSIS
      Rolls a trained forecaster forward, feeding each guess back in to make the next one.
    #>
    [CmdletBinding()]
    [OutputType([double[]])]
    param(
        [Parameter(Mandatory, Position = 0)] $Forecaster,
        [ValidateRange(1, 10000)] [int]$Steps = 30
    )
    $recent = [Collections.Generic.List[float]]::new([float[]]$Forecaster.Recent)
    $value = $Forecaster.Series[-1]
    for ($i = 0; $i -lt $Steps; $i++) {
        $next = $Forecaster.Network.Predict($recent.ToArray())[0]
        $value += $next * $Forecaster.Spread + $Forecaster.Mean
        $recent.RemoveAt(0)
        $recent.Add($next)
        $value
    }
}
