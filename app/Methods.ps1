# "Other methods" in the comparison window: four simpler ways to learn from the same examples.

function Start-Methods {
    # The work is done in small pieces by Update-Methods, so the window keeps answering.
    $compare.Race = $null
    $compare.Finished = $false
    $compare.Text.Heading = 'Learning'
    $compare.Text.Note = 'Each method learns from the same practice examples as your network.'
    $compare.Detail.Heading = 'How they decide'
    $compare.Detail.Note = 'Click a card when they have finished.'
    if ($app.LessonName -eq 'Health') {
        $compare.Finished = $true
        $compare.Cards = @()
        $compare.Methods.Visible = $false; $compare.Detail.Visible = $false
        $compare.Text.SetBounds((Px 16), (Px 60), (Px 928), (Px 148))
        $compare.Text.Heading = 'Nothing to compare here'
        $compare.Text.Note = "These methods learn from examples that come with the right answer: this reading is a fault, that one isn't. In this lesson nobody has marked the faults, so they have nothing to learn from. Your network learns what normal looks like by itself, and that is why it can work here.`n`nTry this comparison in any other lesson."
        return
    }
    $trained = $app.Net.Epoch -or $app.Touched
    $fresh = if (-not $trained) { New-Network }
    if ($fresh) { $fresh.Watch = $null }
    $compare.Job = @{
        Net = $trained ? $app.Net : $fresh; Trained = $trained; At = 0
        Models = @([PSNeuron.NaiveBayes]::new(), [PSNeuron.LogisticRegression]::new(), [PSNeuron.DecisionTree]::new(), [PSNeuron.NearestNeighbors]::new())
    }
    $names = @('Your network') + @($compare.Job.Models | ForEach-Object Name)
    $compare.Cards = [PSNeuron.Ui.MethodView+Card[]]@(foreach ($n in $names) { [PSNeuron.Ui.MethodView+Card]@{ Name = $n; State = 'waiting' } })
    $compare.Methods.SetCards($compare.Cards, $(if ($app.Lesson.View -eq 'Map') { $app.Dots.ToArray() }))
}

function Update-Methods {
    $job = $compare.Job
    if ($compare.Finished) { return }
    $card = $compare.Cards[$job.At]
    if ($job.At -eq 0) {
        if (-not $job.Trained -and $job.Net.Epoch -lt $app.Lesson.RaceEpochs) {
            $null = $job.Net.TrainFor($app.Data, $app.Lesson.RaceEpochs - $job.Net.Epoch, 40)
            $card.State = "training a fresh copy`n$([int](100 * $job.Net.Epoch / $app.Lesson.RaceEpochs))%"
            $compare.Methods.Invalidate()
            return
        }
        $card.Practice = $job.Net.Accuracy($app.Data)
        if ($app.Test) { $card.Unseen = $job.Net.Accuracy($app.Test) }
        if ($app.Lesson.View -eq 'Map') { $card.Predict = [Delegate]::CreateDelegate([Func[float[], float[]]], $job.Net, 'Predict') }
    }
    else {
        $m = $job.Models[$job.At - 1]
        if (-not $card.State.StartsWith('learning')) { $card.State = 'learning'; $compare.Methods.Invalidate(); return }
        $m.Learn($app.Data)
        $card.Practice = $m.Score($app.Data).Accuracy
        if ($app.Test) { $card.Unseen = $m.Score($app.Test).Accuracy }
        if ($app.Lesson.View -eq 'Map') { $card.Side = [Delegate]::CreateDelegate([Func[float[], int]], $m, 'Answer') }
    }
    $card.State = $null
    $compare.Methods.Invalidate()
    $job.At++
    if ($job.At -lt $compare.Cards.Count) { return }
    $compare.Finished = $true
    $app.Compared = 'Others'
    $compare.Text.Heading = 'What this shows'
    $compare.Text.Note = Get-MethodStory
    Show-Method $compare.Methods.Selected
}

function Get-MethodStory {
    $key = if ($app.Test) { 'Unseen' } else { 'Practice' }
    $mine = $compare.Cards[0].$key
    $others = @($compare.Cards | Select-Object -Skip 1 | Sort-Object { -$_.$key })
    $top = $others[0]
    $all = $others | Where-Object { [math]::Abs($_.$key - $top.$key) -lt 1e-9 }
    $names = Join-Words @($all | ForEach-Object { $_.Name })
    $names = $names.Substring(0, 1) + $names.Substring(1).ToLower() -replace 'bayes', 'Bayes'
    $what = if ($app.Test) { 'of the unseen examples' } else { 'of the examples' }
    $story = if ($top.$key -gt $mine + 0.005) { "$names $(if (@($all).Count -gt 1) { 'do' } else { 'does' }) better here: $(Format-Share $top.$key) $what right, against $(Format-Share $mine) for the network." }
    elseif ($top.$key -gt $mine - 0.005) { "$names $(if (@($all).Count -gt 1) { 'do' } else { 'does' }) as well as the network: $(Format-Share $top.$key) $what right." }
    else { "The network does best here, with $(Format-Share $mine) $what right. Of the others, $($names.Substring(0, 1).ToLower() + $names.Substring(1)) comes closest with $(Format-Share $top.$key)." }
    if (-not $compare.Job.Trained) { $story += " Yours wasn't trained yet, so a fresh copy was trained for $(Format-Epochs $app.Lesson.RaceEpochs)." }
    if (-not $app.Test) { $story += ' These are the examples they learned from, so go by the shape of the map as well.' }
    if ($top.$key -gt $mine - 0.005) { "$story`nWhy: on small problems like these, a simple method is often as good, and some are easier to explain. Networks pull ahead when there is a lot of data and one input means little on its own, as with large photos, sound or language." }
    else { "$story`nWhy: networks do well when one input means little on its own and the combination counts, as with words, sound or large photos. On many small problems, a simple method is just as good, so it is always worth a try." }
}

function Show-Method([int]$Index) {
    # How the chosen method decides, with the example that is showing now.
    if (-not $compare.Finished -or -not $compare.Cards.Count) { return }
    $names = @(Get-AnswerNames)
    $row = [float[]](Get-SampleInput)
    $label = Get-SampleLabel
    $name = $compare.Cards[$Index].Name
    $compare.Detail.Heading = "How it decides: $name"
    $compare.Detail.Note = switch ($name) {
        'Your network' {
            $count = ($app.Hidden | Measure-Object -Sum).Sum
            $(if ($count) { "$count hidden neuron$(if ($count -ne 1) { 's' }) each look for something of their own, and the answer combines what they find. Nobody decides what they look for. That is what training works out." } else { 'It has no hidden layer, so it adds up the inputs and compares the total with a limit. That makes it the same as logistic regression.' }) + "`n`nFor $label it says ""$($names[$(if ($names.Count -eq 2 -and $compare.Job.Net.GetSizes()[-1] -eq 1) { [int]($compare.Job.Net.Predict($row)[0] -ge 0.5) } else { [PSNeuron.FastNetwork]::Largest($compare.Job.Net.Predict($row)) })])""."
        }
        'Naive Bayes' {
            $m = $compare.Job.Models[0]
            "For each answer it notes $(if ($m.YesNo) { 'how often each input is on' } else { 'the usual value of each input and how much it varies' }). For a new example it multiplies those chances and takes the likeliest answer. It pretends the inputs have nothing to do with each other. That is the naive part, and it is rarely true, but it often works, and it was long a popular way to filter spam.`n`nFor $label it says ""$($names[$m.Answer($row)])""."
        }
        'Logistic regression' {
            $m = $compare.Job.Models[1]
            "It gives every input one weight for each answer, adds them up, and the highest total wins. It is a neural network without a hidden layer.$(if ($app.Lesson.View -eq 'Map') { ' On a map, its border is always one straight line.' } else { ' It can''t combine inputs into ideas of its own, but you can read off what each one counts for.' })`n`nFor $label it says ""$($names[$m.Answer($row)])""."
        }
        'Decision tree' {
            $m = $compare.Job.Models[2]
            $limits = [Collections.Generic.List[float]]::new()
            $path = $m.Path($row, $limits)
            $asked = for ($i = 0; $i -lt [math]::Min(4, $path.Count); $i++) {
                $input = if ($app.Lesson.InputNames) { $app.Lesson.InputNames[$path[$i].Key] } else { Get-NeuronName 0 $path[$i].Key }
                $said = if ($path[$i].Value) { 'yes' } else { 'no' }
                if ($app.LessonName -eq 'Fault') { "Is ""$input"" in it? $said." }
                elseif ($app.LessonName -eq 'Words') { $w, $back = $input -split ', (?=\d+ back$)'; "Is the word $back ""$w""? $said." }
                else { "Is $input above $($limits[$i].ToString('0.00'))? $said." }
            }
            "It asks a chain of yes-or-no questions. It found them itself: at each point, it takes the question that sorts the examples best. This tree has $($m.Questions) question$(if ($m.Questions -ne 1) { 's' }), and asks at most $($m.Deepest) in a row.`n`nFor ${label}: $($asked -join ' ')$(if ($path.Count -gt 4) { " And $($path.Count - 4) more." }) So it says ""$($names[$m.Answer($row)])""."
        }
        'Nearest neighbors' {
            $m = $compare.Job.Models[3]
            $votes = @($m.Closest($row) | ForEach-Object { $names[[PSNeuron.ScoreCard]::ClassOf($app.Data.Targets[$_])] } | Group-Object | Sort-Object Count -Descending)
            $say = Join-Words @($votes | ForEach-Object { "$($_.Count) for ""$($_.Name)""" })
            "It keeps every example and builds nothing from them. For a new one it looks up the $(if ($m.Votes -eq 1) { 'most similar example and gives the same answer' } else { "$($m.Votes) most similar ones and lets them vote" }). That makes learning instant, but every answer means searching all the examples. $(if ($m.Votes -eq 1) { 'Its practice score is perfect by design' } else { 'Its practice score is flattered' }), because each example finds itself.`n`nFor $label the vote is $say."
        }
    }
}
