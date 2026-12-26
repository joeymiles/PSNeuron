# Looks closer than "how many are right": which answers get mixed up, and whether a simpler method would do as well.

function Get-PSNeuronScore {
    <#
    .SYNOPSIS
      Precision, recall and F1 for every answer a network can give.
    .DESCRIPTION
      Precision: when it gives this answer, how often is it right?
      Recall: of all the rows with this answer, how many does it find?
      F1 combines the two and is only high when both are.
      A value is empty when there is nothing to divide by, for example when an answer was never given.
    .PARAMETER Card
      Scores a [PSNeuron.ScoreCard] instead of a network, for guesses that come from somewhere else.
    .PARAMETER Limit
      For a single output: from which value on it counts as a yes.
    .EXAMPLE
      Get-PSNeuronScore $net $digits.Test | Format-Table
    #>
    [CmdletBinding(DefaultParameterSetName = 'Network')]
    param(
        [Parameter(Mandatory, Position = 0, ParameterSetName = 'Network')] [PSNeuron.FastNetwork]$Network,
        [Parameter(Mandatory, Position = 1, ParameterSetName = 'Network')] [PSNeuron.Dataset]$Data,
        [Parameter(ParameterSetName = 'Network')] [ValidateRange(0.0, 1.0)] [double]$Limit = 0.5,
        [Parameter(Mandatory, ParameterSetName = 'Card')] [PSNeuron.ScoreCard]$Card,
        [string[]]$Names
    )
    if (-not $Card) { $Card = [PSNeuron.ScoreCard]::Of($Network, $Data, $Limit) }
    $value = { param($v) if (-not [double]::IsNaN($v)) { $v } }
    for ($c = 0; $c -lt $Card.Counts.Count; $c++) {
        [pscustomobject]@{
            Answer    = if ($Names) { $Names[$c] } else { $c }
            Rows      = $Card.Really($c)
            Precision = & $value $Card.Precision($c)
            Recall    = & $value $Card.Recall($c)
            F1        = & $value $Card.F1($c)
        }
    }
}

function New-PSNeuronFaultTest {
    <#
    .SYNOPSIS
      Made-up server readings with a few faults among them, and which ones they are.
    .DESCRIPTION
      Faults are rare here, as they are in practice. That makes it a good test for scores.
    .EXAMPLE
      $test = New-PSNeuronFaultTest -Count 1000 -Faults 50
    #>
    param([ValidateRange(10, 100000)] [int]$Count = 1000, [ValidateRange(1, 100000)] [int]$Faults = 50, [int]$Seed = 11)
    if ($Faults -ge $Count) { throw 'There have to be more readings than faults.' }
    $random = [Random]::new($Seed)
    $readings = [float[][]]::new($Count); $isFault = [int[]]::new($Count)
    for ($i = 0; $i -lt $Count; $i++) {
        $kind = if ($i -ge $Faults) { 'None' } elseif ($i % 2) { 'SlowReplies' } else { 'RunawayProcess' }
        $readings[$i] = [float[]](New-PSNeuronServerReading -Fault $kind -Random $random)
        $isFault[$i] = [int]($kind -ne 'None')
    }
    [pscustomobject]@{ Readings = $readings; IsFault = $isFault }
}

function Compare-PSNeuronMethod {
    <#
    .SYNOPSIS
      Trains four simpler methods on the same rows and compares them with your network.
    .DESCRIPTION
      Naive Bayes, logistic regression, a decision tree and nearest neighbors. Practice is the share of
      rows they learned from that they get right, Unseen the share of TestData. Go by Unseen: a method
      that keeps its examples can be perfect on practice rows without having understood anything.
      Model holds the trained method, and its Answer method takes one row of inputs.
    .EXAMPLE
      $digits = Import-PSNeuronDigit
      Compare-PSNeuronMethod $digits.Train -TestData $digits.Test | Format-Table Method, Practice, Unseen
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)] [PSNeuron.Dataset]$Data,
        [PSNeuron.Dataset]$TestData,
        # A trained network to put in the first row.
        [PSNeuron.FastNetwork]$Network
    )
    if ($Network) {
        [pscustomobject]@{ Method = 'Your network'; Practice = $Network.Accuracy($Data); Unseen = if ($TestData) { $Network.Accuracy($TestData) }; Model = $Network }
    }
    foreach ($m in [PSNeuron.NaiveBayes]::new(), [PSNeuron.LogisticRegression]::new(), [PSNeuron.DecisionTree]::new(), [PSNeuron.NearestNeighbors]::new()) {
        $m.Learn($Data)
        [pscustomobject]@{ Method = $m.Name; Practice = $m.Score($Data).Accuracy; Unseen = if ($TestData) { $m.Score($TestData).Accuracy }; Model = $m }
    }
}
