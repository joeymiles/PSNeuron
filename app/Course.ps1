# The beginner course. Every chapter starts with the simplest version, lets it hit a wall,
# and then adds the one idea that gets past it.
#
# A step has: Title, Text, and optionally
#   Setup  prepares the window, so a learner can also jump straight to this step
#   Task   what to do, Done  tells when it has been done, Show  does it for them
#   After  what to say once it is done, Spot  the control to point at, Curve  show the neuron's curve
#   Compare, Scores  the window that the step opens

function Open-CourseLesson([string]$Name, [int[]]$Hidden, [double]$Rate, [double]$Speed = 100) {
    if ($app.LessonName -ne $Name) { Open-Lesson $Name }
    Stop-Training
    Clear-Options
    $app.Hidden = @($Hidden)
    Set-Activation $app.Lesson.Activation
    Set-Rate $Rate
    $sldSpeed.Value = $Speed; Update-SpeedFormat
    Reset-Network
    $lossView.ForgetEarlier()
}
function Set-BadNeuron {
    # Weights that get nearly everything wrong, so there is something to fix.
    Open-CourseLesson Neuron @() 0.5 30
    $app.Net.SetNeuronWeights(0, 0, [float[]](-2, 1, 1))
    Update-Everything
}
function Open-TrainedLesson([string]$Name, [int[]]$Hidden, [double]$Rate, [int]$Epochs) {
    # Keeps a network that is already good enough, so going back and forth doesn't cost any time.
    if ($app.LessonName -eq $Name -and $app.Net.Epoch -ge $Epochs -and -not (Test-OptionsOn) -and -not $app.Own -and $app.Net.Activation -eq $app.Lesson.Activation -and ($app.Hidden -join ',') -eq ($Hidden -join ',') -and -not $app.Moved) { Stop-Training; return }
    Open-Lesson $Name
    Open-CourseLesson $Name $Hidden $Rate
    $null = $app.Net.TrainFor($app.Data, $Epochs, 8000)
    Update-Everything
}
function Open-Spiral { Open-CourseLesson Dots @(10, 10) 0.1 100; Set-DotData @(Get-PSNeuronDotData -Pattern Spiral); $app.Sample = 0; Reset-Network; $lossView.ForgetEarlier() }
function Open-SilentNeurons {
    # ReLU at this learning rate loses neurons from nearly every start, and this start is one of them.
    Open-CourseLesson Health @(8, 2, 8) 0.1 30
    Set-Activation ReLU
    Use-Network (New-Network)
    $app.Net.Reset(1); Update-Everything
}
function Get-SilentCount { [PSNeuron.Checkup]::new($app.Net, $app.Data, 300).Silent }
function Get-Learned { [PSNeuron.Checkup]::new($app.Net, $app.Data, 300).Learned }
function Get-Right { if ($app.Data) { $app.Net.Accuracy($app.Data) } else { 0 } }

$chapters = @(
    @{ Title = 'One neuron'; Steps = @(
            @{ Title = 'A machine that learns from examples'
                Setup = { Set-BadNeuron }
                Text  = 'Each dot on the map is a server. Further right means busier, and further up means more errors. Someone marked the red ones as "needs attention" and the blue ones as "fine". We could write a rule for that. Instead, we will show a machine these examples and let it find the rule. That is machine learning, and sorting things into groups like this is called classification. (The servers are made up.)'
            }
            @{ Title = 'What a neuron does'
                Text = 'The circle on the right is a neuron. It multiplies each input by a number called a weight and adds the results, plus a fixed push called the bias. Then it squeezes the total into a number from 0 to 1. Near 1 means "needs attention". The curve shows the squeeze, and the amber dot is this server.'
                Task = 'Click one of the two lines. A line is a weight.'; Spot = 'Network'; Curve = $true
                Done = { $app.Seen.Edge }; Show = { $app.Seen.Edge = $true; Select-Neuron 1 0; $weightList.Selected = 0; Set-Note 'This connection' (Get-WeightNote 1 0 0) }
                After = 'The card on the right says what that weight does to this server''s total.'
            }
            @{ Title = 'Version 1: set the weights by hand'
                Setup = { Set-BadNeuron }
                Text  = 'The weights are all a neuron knows. Right now they are bad: the red area is where it says "needs attention", and most dots are on the wrong side. Drag the three sliders at the bottom right and watch the border move. A weight above zero means "more of this is a reason to worry".'
                Task  = 'Get at least 90% right by dragging the weights.'; Spot = 'Weights'
                Done  = { (Get-Right) -ge 0.9 }; Show = { $app.Net.SetNeuronWeights(0, 0, [float[]](4, 6, -5)); Update-Everything }
                After = 'You just did by hand what training does. Now imagine a network with a thousand weights. That is the wall: nobody can set those by hand.'
            }
            @{ Title = 'One number for "how wrong"'
                Setup = { Set-BadNeuron }
                Text  = 'To fix itself, the machine needs to know if a change made things better. So we boil all its mistakes down to one number, the loss: compare each answer with the right one, square the difference, and take the average. 0 would be perfect. An epoch is one round through all the examples, with a small correction after each.'
                Task  = 'Press Step to train for one epoch.'; Spot = 'Step'
                Done  = { $app.Net.Epoch -ge 1 }; Show = { Invoke-Step }
                After = 'The border moved a little and the loss changed. The graph on the left keeps track of it.'
            }
            @{ Title = 'Let it find the weights itself'
                Text = 'For each weight, the computer works out one thing: would the mistake grow or shrink if this weight went up a tiny bit? Then it moves every weight a small step in the direction that shrinks the mistake, and repeats. This is called gradient descent. Nearly every neural network is trained this way.'
                Task = 'Press Train and wait until it gets 95% right.'; Spot = 'Train'
                Done = { $app.Net.Epoch -gt 5 -and (Get-Right) -ge 0.95 }; Show = { Start-Training }
                After = 'It found good weights without you. Examples, a model, a loss, and a way to lower it: that is the whole recipe. The rest of this course makes the model better.'
            }
        )
    }
    @{ Title = 'Why networks have layers'; Steps = @(
            @{ Title = 'Version 2 hits a wall'
                Setup = { Open-CourseLesson XOR @() 0.5 300 }
                Text  = 'A new puzzle with only four examples: answer 1 when exactly one of the two inputs is 1. On the map, the red dots are in two opposite corners. We use the same single neuron and the same training as before.'
                Task  = 'Press Train and watch the loss for a few seconds.'; Spot = 'Train'
                Done  = { $app.Net.Epoch -ge 600 }; Show = { Start-Training }
                After = 'Nothing. The loss is stuck near 0.25, which is what you get by always answering "maybe".'
            }
            @{ Title = 'The wall: one neuron draws one straight line'
                Setup = { if ($app.LessonName -ne 'XOR' -or $app.Hidden.Count) { Open-CourseLesson XOR @() 0.5 300 } else { Stop-Training } }
                Text  = 'A single neuron adds up its inputs and checks if the total is high enough. On the map that always gives one straight border. Try it in your head: no straight line puts both red corners on one side and both blue corners on the other. More training can''t help. The model itself is too simple.'
                Task  = 'Press + layer to put neurons between the inputs and the answer.'; Spot = 'AddLayer'
                Done  = { $app.Hidden.Count -ge 1 }; Show = { Invoke-Button $btnAddLayer }
                After = 'The new neurons are called a hidden layer, because they are neither input nor answer.'
            }
            @{ Title = 'Version 3: a hidden layer'
                Setup = { if ($app.LessonName -ne 'XOR' -or -not $app.Hidden.Count) { Open-CourseLesson XOR @(4) 0.5 300 } }
                Text  = 'Now each hidden neuron can draw its own line, and the last neuron combines them. Be patient. The loss often sits still for a while and then suddenly drops, once the hidden neurons have found useful lines.'
                Task  = 'Press Train until all four are right and the loss is low.'; Spot = 'Train'
                Done  = { (Get-Right) -eq 1 -and $app.Net.Loss($app.Data) -lt 0.05 }; Show = { Start-Training }
                After = 'Solved. If a run ever gets stuck, press Reset: it starts from new random weights, and some starts are luckier than others.'
            }
            @{ Title = 'Follow one guess through the network'
                Setup = { if ($app.LessonName -ne 'XOR' -or -not $app.Hidden.Count) { Open-CourseLesson XOR @(4) 0.5 300; $null = $app.Net.TrainFor($app.Data, 4000, 2000); Update-Everything } else { Stop-Training } }
                Text  = 'An answer is made by going from left to right: multiply, add, squeeze, and pass it on. Learning goes the other way. The mistake at the end is passed back from right to left, and each weight gets its share of the blame. That is called backpropagation.'
                Task  = 'Press Follow one example.'; Spot = 'Walk'; Curve = $true
                Done  = { $null -ne $app.Walk }; Show = { Start-Walk }
                After = 'Read along in the card on the right. You can go on to the next chapter at any time.'
            }
        )
    }
    @{ Title = 'How big a step to take'; Steps = @(
            @{ Title = 'Steps that are too small'
                Setup = { Open-CourseLesson Dots @(8, 8) 0.002 100 }
                Text  = 'The red dots are in the middle with blue all around, so the network has to bend its border into a loop. Training moves every weight by a small step each time, and the learning rate sets how small. Here it is set to 0.002.'
                Task  = 'Press Train and watch for 300 epochs.'; Spot = 'Train'
                Done  = { $app.Net.Epoch -ge 300 }; Show = { Start-Training }
                After = 'Hardly any progress. The steps point the right way, but they are tiny.'
            }
            @{ Title = 'Steps that are too big'
                Setup = { if ($app.LessonName -ne 'Dots') { Open-CourseLesson Dots @(8, 8) 0.002 100 } }
                Text  = 'So why not take giant steps? Think of walking down into a valley in fog. You can feel which way is down, but with a huge stride you step right over the bottom and land high on the other side.'
                Task  = 'Drag the learning rate all the way to 5, then press Train.'; Spot = 'Rate'
                Done  = { $app.Net.LearningRate -ge 2 -and $app.Net.Epoch -gt $app.StepEpoch + 150 }; Show = { Set-Rate 5; Reset-Network; Start-Training }
                After = 'The loss jumps around and the map is useless. The size of a step matters as much as its direction.'
            }
            @{ Title = 'Steps that are about right'
                Setup = { if ($app.LessonName -ne 'Dots') { Open-CourseLesson Dots @(8, 8) 5 100 } }
                Text  = 'There is no formula for the best learning rate. People try a few, look at the loss, and adjust. Those giant steps have also pushed the weights to extremes, so start over with fresh ones.'
                Task  = 'Set the learning rate to 0.1, press Reset, then Train.'; Spot = 'Rate'
                Done  = { $app.Net.LearningRate -le 0.5 -and $app.Net.Epoch -gt 5 -and (Get-Right) -ge 0.98 }; Show = { Set-Rate 0.1; Reset-Network; Start-Training }
                After = 'The border has closed into a loop around the red dots. The gray line in the graph is the run before, so you can compare.'
            }
        )
    }
    @{ Title = 'The curve inside a neuron'; Steps = @(
            @{ Title = 'Why the squeeze matters'
                Setup = { Open-CourseLesson Dots @(8, 8) 0.1 100 }
                Text  = 'After adding up, each neuron bends the total with a curve called its activation function. The bend is what makes layers worth having. Without it, a stack of layers can be boiled down to one straight line, and we would be back at the first wall. There are several curves to choose from.'
                Task  = 'Pick another activation in the list and see the curve change.'; Spot = 'Activation'; Curve = $true
                Done  = { $app.Seen.Activation }; Show = { Set-Activation 'ReLU'; $app.Seen.Activation = $true; Update-Everything; Set-Note 'ReLU' $activationNotes.ReLU }
                After = 'The card on the right says what that curve is good at.'
            }
            @{ Title = 'Test it instead of believing it'
                Setup = { Open-CourseLesson Dots @(8, 8) 0.1 100 }
                Text  = 'Why does one choice learn quickly and another crawl? You can find out by experiment: change one thing, keep the rest the same, and try several random starts so luck doesn''t fool you. The window can do that for you.'
                Task  = 'Press Compare settings on the right, and wait for the result.'; Spot = 'Compare'; Compare = $true
                Done  = { $app.Compared }; Show = { Show-Compare }
                After = 'This is how people really choose settings. The button is there in every lesson, and also compares learning rates, network sizes and more.'
            }
        )
    }
    @{ Title = 'Learning or memorizing'; Steps = @(
            @{ Title = 'Version 4 looks perfect'
                Setup = { Open-CourseLesson Digits @(24) 0.02 30; Set-DigitExamples 60; Reset-Network }
                Text  = 'Now something real: 8 by 8 pictures of numbers written by people. Each pixel is an input, and there are ten outputs, one for each digit. We give the network only 60 pictures to learn from, and keep 297 others hidden as a test.'
                Task  = 'Press Train until it knows its 60 pictures.'; Spot = 'Train'
                Done  = { $app.Net.Epoch -ge 60 -and (Get-Right) -ge 0.99 }; Show = { Start-Training }
                After = { "It gets $(Format-Share (Get-Right)) of its own 60 pictures right, but only $(Format-Share $app.Net.Accuracy($app.Test)) of the hidden ones. It memorized its examples instead of learning what a digit looks like." }
            }
            @{ Title = 'The wall is not the network, it is the examples'
                Setup = { if ($app.LessonName -ne 'Digits') { Open-CourseLesson Digits @(24) 0.02 30; Set-DigitExamples 60; Reset-Network } }
                Text  = 'This is called overfitting. A student who learns last year''s answers by heart has the same problem. That is why a network is always tested on examples it has never seen. The best cure is more examples, so that memorizing gets hard and finding the pattern gets easier.'
                Task  = 'Press Learn from 1,500 below the picture, then Train.'; SpotButton = 'Learn from 1,500'
                Done  = { $app.Data.Count -gt 1000 -and $app.Net.Epoch -ge 8 -and $app.Net.Accuracy($app.Test) -ge 0.88 }; Show = { Invoke-LessonButton 'Learn from 1,500'; Start-Training }
                After = { "The same network now reads $(Format-Share $app.Net.Accuracy($app.Test)) of the hidden pictures. More examples did what more training could not." }
            }
            @{ Title = 'Try it with your own handwriting'
                Setup = { if ($app.LessonName -ne 'Digits' -or $app.Data.Count -lt 1000 -or $app.Net.Epoch -lt 5) { Open-CourseLesson Digits @(24) 0.02 30; Set-DigitExamples 1500; Reset-Network; $null = $app.Net.TrainFor($app.Data, 30, 3000); Update-Everything } else { Stop-Training }; Invoke-LessonButton Clear }
                Text  = 'Nobody told it what a 7 looks like. It worked that out from the examples. Draw large and in the middle, and watch the bars: they show how sure it is of each digit. It will also get some wrong. A drawing that looks unlike its examples can fool it, and it may still sound sure.'
                Task  = 'Draw a digit with the mouse.'; Spot = 'Digits'
                Done  = { $view.Digits.HasDrawing }; Show = { $view.Digits.DrawSeven() }
                After = 'Press Clear to draw another.'
            }
        )
    }
    @{ Title = 'From a dot to a cause'; Steps = @(
            @{ Title = 'Two numbers make a dot'
                Setup = { Open-CourseLesson Dots @(8, 8) 0.1 100; $null = $app.Net.TrainFor($app.Data, 400, 3000); Update-Everything }
                Text  = 'You have seen this map before. Two numbers place a dot, and the network finds the border between red and blue. A new dot gets the color of the side it lands on. Now think bigger: what if the dot is a support report, and the sides are causes, such as "expired certificate" or "host key changed"?'
            }
            @{ Title = 'Every word is a direction'
                Setup = { Open-CourseLesson Fault @(12) 0.02 10 }
                Text  = { "A network needs numbers, so each word it knows becomes one input: 1 if the report has it, 0 if not. Instead of two directions, this map has $($app.Reports.Names.Count). Nobody can picture that, but the arithmetic is the same. It learns from $($app.Reports.Learn.Count) made-up reports with a known cause. $($app.Reports.Tests.Count) others are kept back." }
                Task  = 'Press Train until it gets 85% of the unseen reports right.'; Spot = 'Train'
                Done  = { $app.Net.Epoch -ge 20 -and $app.Net.Accuracy($app.Test) -ge 0.85 }; Show = { Start-Training }
                After = { "It finds the cause of $(Format-Share $app.Net.Accuracy($app.Test)) of the reports it has never seen. The red words spoke for its answer, the blue ones against. The network only picks the cause. The fix below it was written by a person." }
            }
            @{ Title = 'See the reports as dots'
                Setup = { if ($app.LessonName -ne 'Fault' -or $app.Own -or $app.Net.Epoch -lt 20) { Open-CourseLesson Fault @(12) 0.02 10; $null = $app.Net.TrainFor($app.Data, 60, 3000); Update-Everything } else { Stop-Training } }
                Text  = 'The hidden layer turns each report into a few numbers of its own, and training pushes reports with the same cause together. Flattened to two directions, you can look at it, just like the decision map. The amber ring is the report in the box.'
                Task  = 'Press Show map below the report.'; SpotButton = 'Show map'
                Done  = { $view.Fault.ShowMap }; Show = { Invoke-LessonButton 'Show map' }
                After = 'Each color is a cause. Change a few words in the box and watch the ring move. Press Reset and Train to see the groups form.'
            }
            @{ Title = 'What it can''t do'
                Setup = { if ($app.LessonName -ne 'Fault' -or $app.Own -or $app.Net.Epoch -lt 20) { Open-CourseLesson Fault @(12) 0.02 10; $null = $app.Net.TrainFor($app.Data, 60, 3000); Update-Everything } else { Stop-Training }; if ($view.Fault.ShowMap) { Invoke-LessonButton 'Show fix' }; if ($app.Report.Cause -eq -1) { Show-TestReport } }
                Text  = 'It learned eight causes, and it divides 100% between those eight, whatever you show it. So a full disk or a slow website also gets a certificate or an SSH cause. A sure answer isn''t always a right answer.'
                Task  = 'Press Unknown problem.'; SpotButton = 'Unknown problem'
                Done  = { $app.Report.Cause -eq -1 }; Show = { Invoke-LessonButton 'Unknown problem' }
                After = 'Wrong, and it can''t tell you so. A few familiar words are enough to fool it. That is why the check comes before the fix: a guess tells you where to look first, and the check tells you if it is true.'
            }
        )
    }
    @{ Title = 'Guessing the next word'; Steps = @(
            @{ Title = 'Version 1 sees one word'
                Setup = { Open-CourseLesson Words @(16) 0.05 3; Set-LookBack 1; $lossView.ForgetEarlier() }
                Text  = 'Sorting reports ignores the order of the words. Writing can''t. So here is a new job: given the start of a sentence, guess the next word. The answers come free, because the text itself shows what follows. This first version sees only one word.'
                Task  = 'Press Train and wait for 20 epochs.'; Spot = 'Train'
                Done  = { $app.Net.Epoch -ge 20 }; Show = { Start-Training }
                After = { "It gets $(Format-Share $app.Net.Accuracy($app.Test)) of the next words right in sentences it has never seen, and more training hardly helps. After ""the"", nearly anything can follow." }
            }
            @{ Title = 'Version 2 looks further back'
                Setup = { if ($app.LessonName -ne 'Words' -or $app.Own) { Open-CourseLesson Words @(16) 0.05 3; Set-LookBack 1 } else { Stop-Training } }
                Text  = 'The wall is not the network but what it gets to see. Seeing only "the", it has little to go on. With three words, "browser checks the" and "server sends the" lead to different guesses. Chat assistants look back over many thousands of words, and use attention to find the ones that matter.'
                Task  = 'Press Look back 3, then Train for 20 epochs.'; SpotButton = 'Look back 3'
                Done  = { $app.TextLesson.LookBack -eq 3 -and $app.Net.Epoch -ge 20 }; Show = { Invoke-LessonButton 'Look back 3'; Start-Training }
                After = { "Now it gets $(Format-Share $app.Net.Accuracy($app.Test)) right. The gray line is the run before, with one word." }
            }
            @{ Title = 'Let it write'
                Setup = { if ($app.LessonName -ne 'Words' -or $app.Own -or $app.TextLesson.LookBack -ne 3 -or $app.Net.Epoch -lt 10) { Open-CourseLesson Words @(16) 0.05 3; $null = $app.Net.TrainFor($app.Data, 25, 4000); Update-Everything } else { Stop-Training }; $app.Wrote = $false; $app.Writing = 0; $view.Words.Box.Text = 'the browser' }
                Text  = 'To write, it guesses a word, adds it to the text, and guesses again. It doesn''t always take the likeliest word, or it would always write the same sentence.'
                Task  = 'Press Write on, and watch the bars change with each word.'; SpotButton = 'Write on'
                Done  = { $app.Wrote }; Show = { Invoke-LessonButton 'Write on' }
                After = 'Read it closely. It sounds like its text, but it may not be true, because it only knows which words tend to follow each other. Bigger models with far more text do much better, and can still make things up.'
            }
        )
    }
    @{ Title = 'What it is good for'; Steps = @(
            @{ Title = 'The same recipe, different jobs'
                Setup = { Open-Lesson Health }
                Text  = 'Sorting things into groups is one job: digits, spam, a photo of a cat. Guessing what comes next is another, and chat assistants are built on it. A third is learning what normal looks like and noticing when something doesn''t fit, as in this Server health lesson. Predicting a number, such as a price or tomorrow''s temperature, works the same way too.'
            }
            @{ Title = 'When not to use one'
                Text = 'If you can write the rule yourself, write the rule. A network needs many examples, can''t say why it chose an answer, and can be badly wrong about things unlike its examples. It is also just one kind of machine learning. A decision tree asks a chain of yes or no questions, and nearest neighbors looks up the most similar past cases. For ordinary tables of numbers, those are often a better first try.'
            }
            @{ Title = 'That is the whole recipe'; Finish = $true
                Text = 'Examples, a model, a loss, and a way to lower it. You can stop here and explore the tabs at the top. Four more chapters show what people add to the recipe: smarter steps, guards against memorizing, a closer look at the mistakes, and simpler machines that do the same job.'
            }
        )
    }
    @{ Title = 'Smarter steps'; Steps = @(
            @{ Title = 'Plain steps on a hard shape'
                Setup = { Open-Spiral }
                Text  = 'Two spirals wound into each other are much harder than a circle. The network has two hidden layers of 10 and a sensible learning rate. So far, every step has followed the latest mistake and then forgotten all about it.'
                Task  = 'Press Train and watch for 300 epochs.'; Spot = 'Train'
                Done  = { $app.Net.Epoch -ge 300 }; Show = { Start-Training }
                After = { "$(Format-Share (Get-Right)) right after $('{0:N0}' -f $app.Net.Epoch) epochs. It would get there, but it takes its time." }
            }
            @{ Title = 'Give every weight its own step size'
                Setup = { if ($app.LessonName -ne 'Dots' -or $app.Hidden.Count -ne 2 -or -not $app.Net.Epoch) { Open-Spiral } else { Stop-Training; Clear-Options; Set-Rate 0.1; Reset-Network; Set-Note 'Fresh start' 'New random weights, so both ways start from nothing. The gray line shows the run with plain steps.' } }
                Text  = 'Momentum lets each step keep part of the speed of the last one, like a ball rolling downhill. Adam does that too. It also evens out the steps, so weights that only get tiny corrections move as well. It is a common first choice for large networks, and it needs a much lower learning rate.'
                Task  = 'Press More options, pick Adam, press Done, and then Train.'; Spot = 'Options'
                Done  = { $app.Options.Method -eq 'Adam' -and $app.Net.Epoch -ge 100 -and (Get-Right) -ge 0.98 }; Show = { $o = $app.Options.Clone(); $o.Method = 'Adam'; Use-Options $o $app.StopAfter (Get-PSNeuronMethodRate Adam 0.1) 0.1; Start-Training }
                After = { "$(Format-Share (Get-Right)) right after $('{0:N0}' -f $app.Net.Epoch) epochs. The gray line is the run with plain steps." }
            }
            @{ Title = 'Is Adam always better?'
                Setup = { if ($app.LessonName -ne 'Dots' -or $app.Hidden.Count -ne 2) { Open-Spiral } else { Stop-Training } }
                Text  = 'One run proves little, because the start is random. So compare all three methods from five starts each. Try it in other lessons later. Plain steps usually get there too, and the difference is how soon.'
                Task  = 'Press Compare settings, pick the Learning method tab, and wait for the result.'; Spot = 'Compare'; Compare = 'Method'
                Done  = { $app.Compared -eq 'Method' }; Show = { Show-Compare Method }
                After = 'More options has other tools too, such as a learning rate that slows down by itself. Point at a button there to read what it does.'
            }
            @{ Title = 'When neurons fall silent'
                Setup = { Open-SilentNeurons }
                Text  = 'Now a different problem. This network uses ReLU, which says 0 for any sum below zero. It is flat there, so a neuron that lands below zero for every example gets no hint which way to move. Most of them stay silent for good. People call these dead neurons.'
                Task  = 'Press Train and wait for 60 epochs.'; Spot = 'Train'
                Done  = { $app.Net.Epoch -ge 60 }; Show = { Start-Training }
                After = { "$(Get-SilentCount) of 18 hidden neurons say 0 to everything, and the network has removed $(Format-Share ([math]::Max(0.0, (Get-Learned)))) of the error." }
            }
            @{ Title = 'A curve that keeps its slope'
                Setup = { if ($app.LessonName -ne 'Health' -or $app.Net.Activation -ne 'ReLU' -or -not $app.Net.Epoch) { Open-SilentNeurons; $null = $app.Net.TrainFor($app.Data, 60, 5000); Update-Everything } else { Stop-Training } }
                Text  = 'Two curves were made to keep some slope below zero. Leaky ReLU lets a hundredth of the sum through. GELU rounds the corner off, and language models such as BERT and GPT-2 use it. So a neuron that has gone quiet still gets small corrections, and has a chance to come back.'
                Task  = 'Pick GELU as the activation, press Reset, and then Train for 60 epochs.'; Spot = 'Activation'
                Done  = { $app.Net.Activation -in 'GELU', 'Leaky ReLU' -and $app.Net.Epoch -ge 60 -and -not [object]::ReferenceEquals($app.Net, $app.StepNet) }; Show = { Set-Activation GELU; Reset-Network; Start-Training }
                After = { "With $($app.Net.Activation), neurons rarely get stuck like that, and the network has removed $(Format-Share ([math]::Max(0.0, (Get-Learned)))) of the error." }
            }
        )
    }
    @{ Title = 'Guards against memorizing'; Steps = @(
            @{ Title = 'Know when to stop'
                Setup = { Open-CourseLesson Words @(16) 0.05 30; if ($app.TextLesson.LookBack -ne 3) { Set-LookBack 3 } }
                Text  = 'Train long enough, and a network starts to learn its examples by heart. The loss on them keeps falling, so it won''t warn you. The trick is to set some examples aside. When it stops getting better on those, stop, and go back to the best weights. That is called early stopping.'
                Task  = 'Press More options, set Stop early to After 10, press Done, and then Train.'; Spot = 'Options'
                Done  = { $app.Net.Watch -and $app.Net.Watch.Stopped }; Show = { Use-Options $app.Options 10 $sldRate.Value $sldRate.Value; Start-Training }
                After = { "It stopped at epoch $($app.Net.Epoch) and went back to epoch $($app.Net.Watch.BestEpoch). In the graph, the red line kept falling while the violet one, for the examples set aside, had turned." }
            }
            @{ Title = 'Make memorizing harder'
                Setup = { Open-CourseLesson Digits @(24) 0.02 30; Set-DigitExamples 60; Reset-Network; $null = $app.Net.TrainFor($app.Data, 100, 5000); $app.Plain = $app.Net.Accuracy($app.Test); Reset-Network; $lossView.ForgetEarlier() }
                Text  = { "Back to the network with only 60 digits. It knows those by heart, but reads just $(Format-Share $app.Plain) of the hidden ones. Weight decay pulls every weight a little towards 0, so only the useful ones stay large. Dropout sends some hidden neurons away for each example, so the rest can't rely on them." }
                Task  = 'Turn on one of the two in More options, press Done, and Train for 100 epochs.'; Spot = 'Options'
                Done  = { ($app.Options.WeightDecay -gt 0 -or $app.Options.Dropout -gt 0) -and $app.Net.Epoch -ge 100 }; Show = { $o = $app.Options.Clone(); $o.Dropout = 0.25; Use-Options $o $app.StopAfter $sldRate.Value $sldRate.Value; Start-Training }
                After = { "Now it reads $(Format-Share $app.Net.Accuracy($app.Test)), against $(Format-Share $app.Plain) before. Don't expect much here. These guards were made for networks with far more weights. With 60 examples, more examples are still the best cure." }
            }
        )
    }
    @{ Title = 'A closer look at the mistakes'; Steps = @(
            @{ Title = '95% right and no use at all'
                Setup = { Open-TrainedLesson Health @(8, 2, 8) 0.1 100 }
                Text  = 'Say 50 of 1,000 server readings show a fault. A program that always answers "healthy" is right 95% of the time and never finds one. So one number for "how many are right" isn''t enough. You have to know which mistakes it makes.'
                Task  = 'Press Score card on the right, read it, and close it again.'; Spot = 'Scores'; Scores = $true
                Done  = { $app.Scored }; Show = { Show-Scores }
                After = 'Precision tells you how far to trust an alarm. Recall tells you how many of the faults it finds. A program that never raises an alarm has a recall of 0.'
            }
            @{ Title = 'You decide where to draw the line'
                Setup = { Open-TrainedLesson Health @(8, 2, 8) 0.1 100 }
                Text  = 'The network only says how odd a reading looks. Someone has to decide how odd is odd enough for an alarm. A low limit finds nearly every fault and wakes people up for nothing. A high limit keeps quiet, also when it shouldn''t.'
                Task  = 'Open the score card again and drag the alarm limit both ways.'; Spot = 'Scores'; Scores = $true
                Done  = { $app.Scored -and $app.Seen.Limit }; Show = { Show-Scores }
                After = 'There is no right answer for everyone. For a fire alarm, a false alarm is better than a missed fire. For a spam filter, losing a real mail is worse than letting some spam through.'
            }
            @{ Title = 'Which digits look alike?'
                Setup = { Open-TrainedLesson Digits @(24) 0.02 30; if ($app.Whole.Count -lt 1000) { Set-DigitExamples 1500; Reset-Network; $null = $app.Net.TrainFor($app.Data, 30, 5000); Update-Everything } }
                Text  = 'With ten answers, there are many ways to be wrong. A confusion matrix shows them all at once: one row for each right answer, one column for each thing it said. Right answers sit on the diagonal, and everything beside it is a mix-up.'
                Task  = 'Press Score card and look for the brightest mistake.'; Spot = 'Scores'; Scores = $true
                Done  = { $app.Scored }; Show = { Show-Scores }
                After = { $w = [PSNeuron.ScoreCard]::Of($app.Net, $app.Test, 0.5).WorstMixUp(); if ($w) { "Its most common mix-up on unseen digits: it said $($w[1]) when it was a $($w[0]). So more examples of those two are a good place to start." } else { 'No mix-ups at all this time. That is rare.' } }
            }
        )
    }
    @{ Title = 'Do you need a network?'; Steps = @(
            @{ Title = 'Four simpler machines'
                Setup = { Open-TrainedLesson Dots @(8, 8) 0.1 400 }
                Text  = 'A network is only one way to learn from examples. Naive Bayes counts what goes with what. Logistic regression draws one straight border. A decision tree asks yes-or-no questions. Nearest neighbors looks up the most similar examples. All four are older than today''s big networks and still in daily use.'
                Task  = 'Press Compare settings and pick the Other methods tab. Click the cards to read more.'; Spot = 'Compare'; Compare = 'Others'
                Done  = { $app.Compared -eq 'Others' }; Show = { Show-Compare Others }
                After = 'Each has a shape it likes to draw. One straight border can''t go around a circle, so logistic regression fails here. The tree draws boxes. The others can go around.'
            }
            @{ Title = 'And on real pictures?'
                Setup = { Open-TrainedLesson Digits @(24) 0.02 30; if ($app.Whole.Count -lt 1000) { Set-DigitExamples 1500; Reset-Network; $null = $app.Net.TrainFor($app.Data, 30, 5000); Update-Everything } }
                Text  = 'Now the handwritten digits. Before you look, guess which of the five reads the most unseen pictures. Go by the unseen score. A method that keeps every example has seen all the answers to its practice questions.'
                Task  = 'Press Compare settings and pick the Other methods tab.'; Spot = 'Compare'; Compare = 'Others'
                Done  = { $app.Compared -eq 'Others' }; Show = { Show-Compare Others }
                After = 'Looking up similar pictures works very well here, because the pictures are tiny and there are 1,500 of them. With large photos it gets slow, and two pictures of the same thing can differ in nearly every pixel. That is where networks pull ahead.'
            }
            @{ Title = 'Now explore'
                Text = 'So try the simple thing first, test it on examples it has never seen, and use a network when it earns its place. From here on, this space is your coach. Open any tab, change anything on the right, and it explains what you did. Make a mess on purpose, and see if you can guess what it will say.'
            }
        )
    }
)

function Format-Share([double]$Share) { "$([math]::Clamp([math]::Round($Share * 100.0), 0.0, $(if ($Share -lt 1) { 99.0 } else { 100.0 })))%" }

function Get-SpotControl($Step) {
    if ($Step.SpotButton) { return $lessonButtons | Where-Object { $_.Text -eq $Step.SpotButton } | Select-Object -First 1 }
    switch ($Step.Spot) {
        'Network' { $network } 'Weights' { $weightList } 'Step' { $btnStep } 'Train' { $btnTrain } 'AddLayer' { $btnAddLayer }
        'Walk' { $btnWalk } 'Compare' { $btnCompare } 'Options' { $btnOptions } 'Scores' { $btnScores } 'Rate' { $sldRate } 'Activation' { $cmbActivation } 'Digits' { $view.Digits }
    }
}

function Start-Course([int]$Chapter = 0, [int]$Step = 0) {
    $app.Course = @{ Chapter = $Chapter; Step = $Step; Done = $false }
    Show-CourseStep
}
function Resume-Course { Start-Course $app.Bookmark.Chapter $app.Bookmark.Step }

function Stop-Course([switch]$Finished) {
    # The place is kept, so the course can go on from the same step later.
    if (-not $app.Course) { return }
    Clear-Spot
    $done = $app.Course.Chapter + 1
    $app.Course = $null
    $app.Change = $null
    if ($Finished) { $app.Bookmark = $null; $app.Finished = $true; $app.Reached = [math]::Min($chapters.Count, [math]::Max($app.Reached, $done)); Save-Progress }
    Update-Curve
    Update-Coach -Now
}

# ---- remembering the place between sessions ----------------------------------

$progressFile = if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'PSNeuron' 'progress.json' }

function Save-Progress {
    if (-not $progressFile -or $SmokeTest) { return }
    try {
        $null = New-Item (Split-Path $progressFile) -ItemType Directory -Force
        @{ Chapter = $app.Bookmark.Chapter; Step = $app.Bookmark.Step; Reached = $app.Reached; Finished = $app.Finished } | ConvertTo-Json | Set-Content -LiteralPath $progressFile
    }
    catch { Set-Note 'Your place was not saved' "The course will start from the beginning next time. $($_.Exception.Message)" }
}

function Read-Progress {
    if (-not $progressFile -or -not (Test-Path -LiteralPath $progressFile)) { return }
    try {
        $p = Get-Content -LiteralPath $progressFile -Raw | ConvertFrom-Json
        $app.Reached = [math]::Clamp([int]$p.Reached, 0, $chapters.Count)
        $app.Finished = [bool]$p.Finished
        # A newer version may have other steps, so a place that no longer exists is ignored.
        if ($null -ne $p.Chapter -and $p.Chapter -ge 0 -and $p.Chapter -lt $chapters.Count -and $p.Step -ge 0 -and $p.Step -lt $chapters[$p.Chapter].Steps.Count) {
            $app.Bookmark = @{ Chapter = [int]$p.Chapter; Step = [int]$p.Step }
        }
    }
    catch { return }
}

function Clear-Spot { if ($app.Spot) { $app.Spot.Spot = $false; $app.Spot = $null } }

function Get-CourseStep { $chapters[$app.Course.Chapter].Steps[$app.Course.Step] }

function Show-CourseStep {
    $step = Get-CourseStep
    Stop-Walk
    Clear-Spot
    $app.Seen = @{ Edge = $false; Activation = $false; Limit = $false }
    $app.Compared = $null
    $app.Scored = $false
    $app.Course.Done = $false
    $app.Change = $null
    $app.Bookmark = @{ Chapter = $app.Course.Chapter; Step = $app.Course.Step }
    $app.Reached = [math]::Max($app.Reached, $app.Course.Chapter)
    Save-Progress
    # Options picked while looking around would get in the way of the step.
    if (Test-OptionsOn) { $rate = (Get-Setup).PlainRate; Clear-Options; Set-Rate $rate; Reset-Network; Set-Note 'Back to plain steps' 'This step needs the usual settings, so everything in More options is off again and the network starts over.' }
    if ($step.Setup) { & $step.Setup }
    $app.StepEpoch = $app.Net.Epoch
    $app.StepNet = $app.Net
    $app.Spot = Get-SpotControl $step
    if ($app.Spot) { $app.Spot.Spot = $true }
    Update-CourseText
}

function Update-CourseText {
    $c = $app.Course; $step = Get-CourseStep; $chapter = $chapters[$c.Chapter]
    $task = if ($c.Done) { if ($step.After -is [scriptblock]) { & $step.After } else { $step.After } } else { $step.Task }
    $words = if ($step.Text -is [scriptblock]) { & $step.Text } else { $step.Text }
    $guide.Show(("Chapter $($c.Chapter + 1) of $($chapters.Count): $($chapter.Title), step $($c.Step + 1) of $($chapter.Steps.Count)" -replace "\?,", "?"), $step.Title, $words, $null, $task, $c.Done, $theme::Amber)
    if ($step.Curve) { Update-Curve } else { $guide.SetCurve($null, [double]::NaN) }
    $last = $c.Chapter -eq $chapters.Count - 1 -and $c.Step -eq $chapter.Steps.Count - 1
    $buttons = @()
    if ($c.Chapter -or $c.Step) { $buttons += @{ Text = 'Back'; Click = { Move-Course -1 } } }
    if ($step.Task -and -not $c.Done) {
        if ($step.Compare) { $buttons += @{ Text = 'Compare settings'; Click = { Show-Compare $(if ((Get-CourseStep).Compare -is [string]) { (Get-CourseStep).Compare }) }; Primary = $true } }
        elseif ($step.Scores) { $buttons += @{ Text = 'Score card'; Click = { Show-Scores }; Primary = $true } }
        else { $buttons += @{ Text = 'Do it for me'; Click = { & (Get-CourseStep).Show } } }
        $buttons += @{ Text = 'Skip'; Click = { Move-Course 1 } }
    }
    elseif ($last) {
        $buttons += @{ Text = 'Finish'; Click = { Stop-Course -Finished }; Primary = $true }
        $buttons += @{ Text = 'Second course: how a car learns to see'; Click = { Stop-Course -Finished; Show-CarCourse } }
    }
    else {
        $buttons += @{ Text = 'Next'; Click = { Move-Course 1 }; Primary = $true }
        if ($step.Finish) { $buttons += @{ Text = 'Finish here'; Click = { Stop-Course -Finished } } }
    }
    if (-not $last) { $buttons += @{ Text = 'Pause course'; Click = { Stop-Course; Set-Note 'The course is paused' 'Look around as long as you like. Continue course, at the bottom, takes you back to the same step.' } } }
    Set-GuideButtons $buttons
}

function Move-Course([int]$By) {
    $c = $app.Course
    $c.Step += $By
    if ($c.Step -ge $chapters[$c.Chapter].Steps.Count) { $c.Chapter++; $c.Step = 0 }
    elseif ($c.Step -lt 0) { $c.Chapter--; $c.Step = $chapters[$c.Chapter].Steps.Count - 1 }
    if ($c.Chapter -ge $chapters.Count) { Stop-Course -Finished; return }
    Show-CourseStep
}

function Update-Course {
    # Notices when the learner has done what the step asks for.
    if (-not $app.Course) { return }
    $step = Get-CourseStep
    if ($step.Task -and -not $app.Course.Done -and (& $step.Done)) {
        $app.Course.Done = $true
        $app.Change = $null
        Clear-Spot
        Update-CourseText
    }
    elseif ($step.Curve -and -not $app.Change) { Update-Curve }
}
