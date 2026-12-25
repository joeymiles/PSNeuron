# Learning from text: guessing the next word, and matching a support report to a likely cause.

function New-PSNeuronTextLesson {
    <#
    .SYNOPSIS
      Turns text into practice for guessing the next word.
    .DESCRIPTION
      Every place in the text becomes one example: the words before it are the inputs, and the word
      that follows is the answer. Every sixth sentence is kept back as a test.
      LookBack is how many words the network gets to see.
    .EXAMPLE
      $lesson = New-PSNeuronTextLesson (Get-Content ./data/next-word.txt)
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)] [AllowEmptyString()] [string[]]$Text,
        [ValidateRange(1, 8)] [int]$LookBack = 3,
        # Only the most common words are learned, because every word costs an input for each place and an output.
        [ValidateRange(10, 1000)] [int]$MostWords = 200
    )
    $words = [PSNeuron.Words]::OfText((($Text -split '\r?\n' | Where-Object { $_ -notmatch '^\s*#' }) -join "`n"))
    $sentences = [Collections.Generic.List[string[]]]::new()
    $one = [Collections.Generic.List[string]]::new()
    foreach ($w in $words) {
        $one.Add($w)
        # Text without full stops is cut into pieces, so there is still something to keep back.
        if ($w -eq '.' -or $one.Count -ge 40) { if ($one.Count -gt 1) { $sentences.Add($one.ToArray()) }; $one.Clear() }
    }
    if ($one.Count -gt 1) { $sentences.Add($one.ToArray()) }
    if ($sentences.Count -lt 12) { throw 'The text needs at least 12 sentences.' }

    $train = [Collections.Generic.List[string[]]]::new(); $test = [Collections.Generic.List[string[]]]::new()
    for ($i = 0; $i -lt $sentences.Count; $i++) { if ($i % 6 -eq 5) { $test.Add($sentences[$i]) } else { $train.Add($sentences[$i]) } }
    $common = $train | ForEach-Object { $_ } | Group-Object -NoElement | Sort-Object @{ Expression = 'Count'; Descending = $true }, Name | Select-Object -First $MostWords
    $names = [string[]]@($common.Name | Sort-Object)
    $known = [Collections.Generic.Dictionary[string, int]]::new()
    foreach ($n in $names) { $known[$n] = $known.Count }

    $lesson = [pscustomobject]@{ Names = $names; Known = $known; LookBack = $LookBack; Data = $null; Test = $null; Sentences = $train; Starts = $null }
    $lesson.Data = ConvertTo-NextWordData $train $lesson
    $lesson.Test = ConvertTo-NextWordData $test $lesson
    $lesson
}

function ConvertTo-NextWordData($Sentences, $Lesson) {
    $x = [Collections.Generic.List[float[]]]::new(); $y = [Collections.Generic.List[float[]]]::new()
    $starts = [Collections.Generic.List[string]]::new()
    foreach ($s in $Sentences) {
        for ($i = 0; $i -lt $s.Count; $i++) {
            if (-not $Lesson.Known.ContainsKey($s[$i])) { continue }
            $answer = [float[]]::new($Lesson.Names.Count)
            $answer[$Lesson.Known[$s[$i]]] = 1
            $x.Add([PSNeuron.Words]::MarkPlaces($s, $i, $Lesson.LookBack, $Lesson.Known))
            $y.Add($answer)
            $starts.Add(($s | Select-Object -First $i) -join ' ')
        }
    }
    if (-not $Lesson.Starts) { $Lesson.Starts = $starts.ToArray() }
    [PSNeuron.Dataset]::new($x.ToArray(), $y.ToArray())
}

function ConvertTo-PSNeuronWordInput($Lesson, [string]$Text) {
    # Only the words of the sentence being written count. After a full stop a new one begins.
    $words = [PSNeuron.Words]::OfText($Text)
    $from = [array]::LastIndexOf($words, '.') + 1
    $words = [string[]]@(if ($from -lt $words.Count) { $words[$from..($words.Count - 1)] })
    [PSNeuron.Words]::MarkPlaces($words, $words.Count, $Lesson.LookBack, $Lesson.Known)
}

function Get-PSNeuronNextWord {
    <#
    .SYNOPSIS
      The likeliest next words after a piece of text, and how sure the network is of each.
    .EXAMPLE
      Get-PSNeuronNextWord $net $lesson 'the browser checks'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)] [PSNeuron.FastNetwork]$Network,
        [Parameter(Mandatory, Position = 1)] $Lesson,
        [Parameter(Position = 2)] [string]$Text = '',
        [int]$Top = 5
    )
    $shares = $Network.Predict((ConvertTo-PSNeuronWordInput $Lesson $Text))
    0..($shares.Count - 1) | Sort-Object { -$shares[$_] } | Select-Object -First $Top | ForEach-Object { [pscustomobject]@{ Word = $Lesson.Names[$_]; Share = $shares[$_] } }
}

function Import-PSNeuronReport {
    <#
    .SYNOPSIS
      Loads support reports with known causes, ready to learn from.
    .DESCRIPTION
      The CSV needs the columns Report and Cause. Two more are optional: Fix holds what to do about
      the cause, and Use says Learn or Test. Without Use, every sixth report of a cause is the test.
      Each word that turns up in at least two practice reports becomes an input.
    .EXAMPLE
      $lesson = Import-PSNeuronReport
    .EXAMPLE
      $lesson = Import-PSNeuronReport ./my-tickets.csv
    #>
    [CmdletBinding()]
    param([Parameter(Position = 0)] [string]$Path)
    $folder = Join-Path $PSScriptRoot '..' '..' 'data'
    $own = [bool]$Path
    if (-not $own) { $Path = Join-Path $folder 'support-reports.csv' }
    $all = @(Import-Csv -LiteralPath $Path)
    if (-not $all.Count -or -not $all[0].PSObject.Properties['Report'] -or -not $all[0].PSObject.Properties['Cause']) { throw 'The file needs the columns Report and Cause.' }
    $rows = @($all | Where-Object { $_.Cause -and $_.Report })
    $names = [string[]]@($rows | ForEach-Object { $_.Cause.Trim() } | Select-Object -Unique)
    if ($names.Count -lt 2) { throw 'The file needs at least two different causes.' }
    if ($names.Count -gt 12) { throw "The file has $($names.Count) different causes. Twelve is the most this lesson can show." }

    $learn = [Collections.Generic.List[object]]::new(); $test = [Collections.Generic.List[object]]::new()
    $seen = @{}
    foreach ($r in $rows) {
        $cause = $r.Cause.Trim()
        $seen[$cause] = 1 + $seen[$cause]
        $isTest = if ($r.PSObject.Properties['Use']) { $r.Use -eq 'Test' } else { $seen[$cause] % 6 -eq 0 }
        $item = [pscustomobject]@{ Text = $r.Report; Cause = [array]::IndexOf($names, $cause) }
        if ($isTest) { $test.Add($item) } else { $learn.Add($item) }
    }
    if (-not $test.Count) { throw 'There is nothing to test with. Give a cause at least six reports.' }
    foreach ($i in 0..($names.Count - 1)) { if (-not ($learn | Where-Object Cause -EQ $i)) { throw "No report to learn from for: $($names[$i])" } }

    # Words that say how a sentence is built, or belong to made-up addresses, not what it is about.
    $small = 'the', 'is', 'are', 'was', 'an', 'and', 'or', 'of', 'to', 'in', 'on', 'at', 'it', 'its', 'for', 'by', 'be', 'we', 'our', 'my', 'me', 'this', 'that', 'with', 'from', 'but', 'has', 'have', 'as', 'so', 'if', 'www', 'example', 'com'
    $common = $learn | ForEach-Object { [PSNeuron.Words]::OfReport($_.Text) | Select-Object -Unique } | Where-Object { $_ -notin $small } | Group-Object -NoElement | Where-Object Count -GE 2
    $words = [string[]]@($common.Name | Sort-Object)
    if ($words.Count -lt 5) { throw 'The reports share too few words to learn from.' }
    $known = [Collections.Generic.Dictionary[string, int]]::new()
    foreach ($w in $words) { $known[$w] = $known.Count }

    $advice = @{}
    if (-not $own) { foreach ($c in Import-Csv (Join-Path $folder 'support-causes.csv')) { $advice[$c.Cause] = @{ Check = $c.Check; Fix = $c.Fix } } }
    else { foreach ($r in $rows) { if ($r.PSObject.Properties['Fix'] -and $r.Fix) { $advice[$r.Cause.Trim()] = @{ Check = ''; Fix = $r.Fix } } } }
    $data = { param($items)
        $x = [float[][]]::new($items.Count); $y = [float[][]]::new($items.Count)
        for ($i = 0; $i -lt $items.Count; $i++) {
            $x[$i] = [PSNeuron.Words]::Mark([PSNeuron.Words]::OfReport($items[$i].Text), $known)
            $y[$i] = [float[]]::new($names.Count); $y[$i][$items[$i].Cause] = 1
        }
        [PSNeuron.Dataset]::new($x, $y)
    }
    [pscustomobject]@{
        Names = $words; Known = $known; Causes = $names; Advice = $advice
        Learn = $learn.ToArray(); Tests = $test.ToArray(); Others = [string[]]@($all | Where-Object { -not $_.Cause -and $_.Report } | ForEach-Object Report)
        Data = & $data $learn; Test = & $data $test
    }
}

function Get-PSNeuronCause {
    <#
    .SYNOPSIS
      The likely causes of a report, the words that spoke for each, and what to do about it.
    .DESCRIPTION
      The network only picks from the causes it learned. The fix is written by a person and looked up.
      KnownWords says how much of the report it could read. With few of them, don't trust the answer. Even with many it can be sure and wrong.
    .EXAMPLE
      Get-PSNeuronCause $net $lesson 'deploy@web01: Permission denied (publickey).'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)] [PSNeuron.FastNetwork]$Network,
        [Parameter(Mandatory, Position = 1)] $Lesson,
        [Parameter(Mandatory, Position = 2)] [string]$Report,
        [int]$Top = 3
    )
    $said = @([PSNeuron.Words]::OfReport($Report) | Select-Object -Unique)
    $row = [PSNeuron.Words]::Mark($said, $Lesson.Known)
    $shares = $Network.Predict($row)
    $on = @(0..($row.Count - 1) | Where-Object { $row[$_] })
    foreach ($c in 0..($shares.Count - 1) | Sort-Object { -$shares[$_] } | Select-Object -First $Top) {
        $clues = [PSNeuron.Words]::Clues($Network, $row, $c)
        [pscustomobject]@{
            Cause      = $Lesson.Causes[$c]
            Share      = $shares[$c]
            Words      = [string[]]@($on | Where-Object { $clues[$_] -gt 0 } | Sort-Object { -$clues[$_] } | Select-Object -First 5 | ForEach-Object { $Lesson.Names[$_] })
            KnownWords = "$($on.Count) of $($said.Count)"
            Check      = $Lesson.Advice[$Lesson.Causes[$c]].Check
            Fix        = $Lesson.Advice[$Lesson.Causes[$c]].Fix
        }
    }
}
