# Plain-English explanations of what is on screen. Layer 0 is the inputs.

function Get-NeuronName([int]$Layer, [int]$Index) {
    if ($Layer -eq 0) {
        if ($app.Lesson.InputNames) { return $app.Lesson.InputNames[$Index] }
        return "pixel $([math]::Floor($Index / 8) + 1),$($Index % 8 + 1)"
    }
    if ($Layer -eq $app.Net.LayerCount) { return "output '$($app.Lesson.OutputNames[$Index])'" }
    "H$Layer.$($Index + 1)"
}

function Get-NeuronNote([int]$Layer, [int]$Index) {
    $value = $app.Values[$Layer][$Index]
    if ($Layer -eq 0) { return ('{0} is {1:F2} in {2}. It feeds the first layer.' -f (Get-NeuronName 0 $Index), $value, (Get-SampleLabel)) }
    $size = $app.Values[$Layer - 1].Count
    $sum = $app.Net.GetWeight($Layer - 1, $Index, $size)
    for ($i = 0; $i -lt $size; $i++) { $sum += $app.Net.GetWeight($Layer - 1, $Index, $i) * $app.Values[$Layer - 1][$i] }
    $function = if ($Layer -eq $app.Net.LayerCount) { $app.Net.OutputActivation } else { $app.Net.Activation }
    '{0} adds up its weighted inputs and bias to {1:F2}. {2} turns that into {3:F2}.' -f (Get-NeuronName $Layer $Index), $sum, $function, $value
}

function Get-WeightNote([int]$Layer, [int]$Index, [int]$From) {
    $w = $app.Net.GetWeight($Layer - 1, $Index, $From)
    $to = Get-NeuronName $Layer $Index
    if ($From -eq $app.Values[$Layer - 1].Count) {
        return ('Bias {0:F2}: a push {1} always gets, whatever the inputs are.' -f $w, $to)
    }
    $value = $app.Values[$Layer - 1][$From]
    $push = $w * $value
    $effect = if ($push -gt 0.05) { 'pushes it up' } elseif ($push -lt -0.05) { 'pushes it down' } else { 'barely moves it' }
    '{0} is {1:F2}. Times the weight {2:F2} that gives {3:F2}, which {4} ({5}).' -f (Get-NeuronName ($Layer - 1) $From), $value, $w, $push, $effect, $to
}

function Get-WalkSteps {
    # Follows one example through the network. Big layers show only their strongest parts.
    $steps = [Collections.Generic.List[object]]::new()
    $add = { param($l, $i, $f, $t) $steps.Add([pscustomobject]@{ Layer = $l; Index = $i; From = $f; Text = $t }) }
    $inputs = @(0..($app.Values[0].Count - 1) | Where-Object { -not $app.Lesson.OnlyActive -or $app.Values[0][$_] })
    if ($inputs.Count -le 8) { foreach ($i in $inputs) { & $add 0 $i -1 (Get-NeuronNote 0 $i) } }
    for ($l = 1; $l -le $app.Net.LayerCount; $l++) {
        $size = $app.Values[$l - 1].Count
        $neurons = 0..($app.Values[$l].Count - 1) | Sort-Object { -[math]::Abs($app.Values[$l][$_]) } | Select-Object -First 4 | Sort-Object
        foreach ($n in $neurons) {
            # An input at 0 adds nothing, whatever its weight is, so long lists leave those out.
            $sources = 0..($size - 1) | Where-Object { $size -le 8 -or $app.Values[$l - 1][$_] -ne 0 } | Sort-Object { -[math]::Abs($app.Net.GetWeight($l - 1, $n, $_) * $app.Values[$l - 1][$_]) } | Select-Object -First 3 | Sort-Object
            foreach ($s in $sources) { & $add $l $n $s (Get-WeightNote $l $n $s) }
            & $add $l $n -1 (Get-NeuronNote $l $n)
        }
    }
    , $steps
}

function Format-Loss([double]$Value) { if ($Value -lt 0.001) { $Value.ToString('F6') } else { $Value.ToString('F4') } }

function Format-Examples { if ($app.Data.Count -eq 1) { 'the only example' } else { 'all {0:N0} examples' -f $app.Data.Count } }

function Get-TrainingNote {
    $h = $app.Net.LossHistory
    if ($h.Count -lt 2) { return 'Each epoch tries every example once and nudges the weights towards a better answer.' }
    'Each epoch tries {0} and nudges every weight after each one. Loss went from {1} to {2}.{3}' -f (Format-Examples), (Format-Loss $h[0]), (Format-Loss $h[$h.Count - 1]), $(if (-not $app.Course) { ' The coach below says what that means.' })
}

$helpText = @'
FINDING YOUR WAY
- Courses, at the top right, has two courses. Pause whenever you like: your place is kept, and Continue course takes you back to it.
- The tabs at the top are lessons to explore on your own. Opening one pauses the course.
- The space at the bottom always tells you what is going on. In a course it shows the step, otherwise it is your coach. When you change a layer, a neuron, the learning rate or the activation, it explains what you did and follows the effect.
- Compare settings, on the right, trains several choices side by side and shows which works best.

WHAT YOU ARE LOOKING AT
Circles are neurons. Lines are weights: how strongly one neuron listens to another. Red means positive and blue means negative, everywhere: a red line adds, a blue line subtracts, and thicker lines count for more. A bright red circle is saying something near 1.

TRAINING
An epoch tries every example once. After each example, every weight is nudged a little so the next guess is less wrong. Loss measures how wrong the guesses are, and lower is better.

WORDS
- Neuron: adds up its weighted inputs and bends the total with a curve.
- Weight: how much one input counts. Below zero, it counts against.
- Bias: a fixed push the neuron always gets.
- Activation: the curve that bends the total. Without it, layers would be pointless.
- Hidden layer: neurons between the inputs and the answer.
- Epoch: one round through all the examples.
- Loss: how wrong the answers are, as one number.
- Learning rate: the size of each correction.
- Gradient descent: moving every weight a little in the direction that lowers the loss.
- Backpropagation: working out each weight's share of the blame, from the answer back to the inputs.
- Overfitting: remembering the examples instead of learning from them.
- Backbone and heads: one shared first part of a network, and small parts on top that each answer one question.
- Next word: the task chat assistants are trained on. Guess a word, add it, and guess again.
- Attention: each part of the answer learns which inputs to look at, and how much.

HOW TO GET BETTER RESULTS
Change one thing at a time. If the loss jumps around, lower the learning rate. If it barely moves, raise it or give it more time. If it levels off too early, add neurons. If it does well on its examples but badly on new ones, get more examples. The coach at the bottom checks these for you.

THINGS TO TRY
- Click a neuron, then drag its weights and watch the answer change.
- In Troubleshooting, paste an error message of your own and see which words decide the answer. Nothing you type leaves this computer.
- In Next word, load a text of your own and let it write in that style.
- Double-click a weight's number to type a value.
- Right-click a neuron to randomize it or clear its bias.
- Switch the engine to PowerShell. It does the same arithmetic in code you can read, and shows why the C# engine exists.

KEYS
Space: train one epoch     Esc: stop     R: reset
'@
