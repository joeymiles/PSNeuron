# Practice data for the lessons.

function Get-PSNeuronAlertData {
    <#
    .SYNOPSIS
      Made-up servers for the first lesson: load, errors, and 1 if someone had to look at it.
    .DESCRIPTION
      One straight line can separate them, so a single neuron can learn this.
    #>
    param([ValidateRange(4, 2000)] [int]$Count = 60, [int]$Seed = 3)
    $random = [Random]::new($Seed)
    $made = 0
    while ($made -lt $Count) {
        $load = $random.NextDouble()
        $errors = $random.NextDouble()
        $trouble = 0.8 * $load + 1.2 * $errors - 1
        # Leave a gap around the line, and keep the two groups the same size.
        if ([math]::Abs($trouble) -lt 0.08 -or ($trouble -gt 0) -ne ($made % 2 -eq 1)) { continue }
        $made++
        , [float[]]($load, $errors, [int]($trouble -gt 0))
    }
}

function Get-PSNeuronXorData {
    <#
    .SYNOPSIS
      The four XOR rows: x0, x1, answer. The answer is 1 when exactly one input is 1.
    #>
    , [float[]](0, 0, 0)
    , [float[]](0, 1, 1)
    , [float[]](1, 0, 1)
    , [float[]](1, 1, 0)
}

function Get-PSNeuronSineForecastData {
    <#
    .SYNOPSIS
      Rows of consecutive sine values followed by the next one, scaled to 0..1.
    .PARAMETER Window
      Number of past samples used as inputs.
    .PARAMETER Count
      Number of rows.
    .PARAMETER Step
      Angle in radians between samples.
    #>
    param(
        [ValidateRange(1, 1000)] [int]$Window = 4,
        [ValidateRange(1, 100000)] [int]$Count = 48,
        [double]$Step = 0.25
    )
    $series = [float[]]@(for ($i = 0; $i -lt $Window + $Count; $i++) { 0.5 + 0.5 * [math]::Sin($i * $Step) })
    for ($r = 0; $r -lt $Count; $r++) { , [float[]]$series[$r..($r + $Window)] }
}

function Get-PSNeuronDotData {
    <#
    .SYNOPSIS
      Two-colour dots for the decision map: x and y from 0 to 1, then 0 or 1 for the colour.
    #>
    param(
        [ValidateSet('Circle', 'Moons', 'Spiral', 'Corners')] [string]$Pattern = 'Circle',
        [ValidateRange(4, 2000)] [int]$Count = 120,
        [int]$Seed = 1
    )
    $random = [Random]::new($Seed)
    for ($i = 0; $i -lt $Count; $i++) {
        $class = $i % 2
        $u = $random.NextDouble()
        $jx = ($random.NextDouble() - 0.5) * 0.05
        $jy = ($random.NextDouble() - 0.5) * 0.05
        switch ($Pattern) {
            'Circle' {
                $radius = if ($class) { 0.16 * [math]::Sqrt($random.NextDouble()) } else { 0.3 + 0.12 * $random.NextDouble() }
                $x = 0.5 + $radius * [math]::Cos($u * 2 * [math]::PI)
                $y = 0.5 + $radius * [math]::Sin($u * 2 * [math]::PI)
            }
            'Moons' {
                $a = $u * [math]::PI
                if ($class) { $x = 0.38 + 0.25 * [math]::Cos($a); $y = 0.42 + 0.3 * [math]::Sin($a) }
                else { $x = 0.63 - 0.25 * [math]::Cos($a); $y = 0.58 - 0.3 * [math]::Sin($a) }
            }
            'Spiral' {
                $t = 0.12 + 0.88 * $u
                $a = $t * 1.35 * 2 * [math]::PI + $class * [math]::PI
                $x = 0.5 + 0.42 * $t * [math]::Cos($a)
                $y = 0.5 + 0.42 * $t * [math]::Sin($a)
                $jx *= 0.5; $jy *= 0.5
            }
            'Corners' {
                $x = 0.1 + 0.3 * $u + 0.5 * $random.Next(2)
                $side = ($x -gt 0.5) -xor [bool]$class
                $y = 0.1 + 0.3 * $random.NextDouble() + 0.5 * [int]$side
            }
        }
        , [float[]](($x + $jx), ($y + $jy), $class)
    }
}

function Import-PSNeuronDigit {
    <#
    .SYNOPSIS
      Loads 1,797 handwritten digits, each an 8 x 8 picture with ink from 0 to 1.
    .DESCRIPTION
      Returns Train (the first 1,500) and Test (the last 297). Answers are ten outputs, one per digit.
    #>
    param([string]$Path = (Join-Path $PSScriptRoot '..' '..' 'data' 'digits.csv'))
    $lines = [IO.File]::ReadAllLines((Resolve-Path -LiteralPath $Path).ProviderPath)
    $count = $lines.Count - 1
    $x = [float[][]]::new($count)
    $y = [float[][]]::new($count)
    for ($r = 0; $r -lt $count; $r++) {
        $values = [float[]]$lines[$r + 1].Split(',')
        $answer = [float[]]::new(10)
        $answer[[int]$values[64]] = 1
        $pixels = [float[]]::new(64)
        for ($i = 0; $i -lt 64; $i++) { $pixels[$i] = $values[$i] / 16 }
        $x[$r] = $pixels
        $y[$r] = $answer
    }
    $all = [PSNeuron.Dataset]::new($x, $y)
    $train = [int][math]::Floor($count * 1500 / 1797)
    [pscustomobject]@{ Train = $all.Slice(0, $train); Test = $all.Slice($train, $count - $train) }
}

function New-PSNeuronServerReading {
    <#
    .SYNOPSIS
      Makes up server readings for practice, each from 0 to 1.
    .DESCRIPTION
      The order is CPU, memory, disk, network, requests, response time. In healthy readings
      they rise and fall together. A fault breaks the pattern while each value on its own
      still looks normal.
    #>
    param(
        [ValidateRange(1, 1000000)] [int]$Count = 1,
        [ValidateSet('None', 'RunawayProcess', 'SlowReplies')] [string]$Fault = 'None',
        [Random]$Random = [Random]::new()
    )
    for ($i = 0; $i -lt $Count; $i++) {
        $load = $Random.NextDouble()
        $disk = $Random.NextDouble()
        if ($Fault -ne 'None') { $load *= 0.3; $disk *= 0.5 }
        $row = [double[]](
            (0.1 + 0.75 * $load), (0.3 + 0.4 * $load), (0.1 + 0.7 * $disk),
            (0.1 + 0.6 * $load + 0.2 * $disk), (0.05 + 0.85 * $load), (0.1 + 0.35 * $load + 0.4 * $disk))
        if ($Fault -eq 'RunawayProcess') { $row[0] = 0.72 }
        if ($Fault -eq 'SlowReplies') { $row[5] = 0.66 }
        $reading = [float[]]::new(6)
        for ($k = 0; $k -lt 6; $k++) {
            $noise = ($Random.NextDouble() + $Random.NextDouble() + $Random.NextDouble() - 1.5) * 0.06
            $reading[$k] = [math]::Clamp($row[$k] + $noise, 0.0, 1.0)
        }
        , $reading
    }
}

function Get-PSNeuronSurprise {
    <#
    .SYNOPSIS
      How badly a network that learned to repeat normal readings fails to repeat this one.
    #>
    [OutputType([double])]
    param(
        [Parameter(Mandatory, Position = 0)] [PSNeuron.FastNetwork]$Network,
        [Parameter(Mandatory, Position = 1)] [float[]]$Reading
    )
    $repeat = $Network.Predict($Reading)
    $sum = 0.0
    for ($i = 0; $i -lt $Reading.Count; $i++) { $sum += [math]::Pow($repeat[$i] - $Reading[$i], 2) }
    [math]::Sqrt($sum / $Reading.Count)
}
