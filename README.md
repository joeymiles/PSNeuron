# PSNeuron

Watch a small neural network learn, then take it apart. PSNeuron is a teaching tool for **PowerShell**: a window where you can see every neuron and weight at work, a module you can use in your own scripts, and a readable engine that shows how it is all done.

![PSNeuron spotting a runaway process in a set of server readings](docs/psneuron-gui.png)

## Try it

You need [PowerShell 7.4 or newer](https://learn.microsoft.com/powershell/scripting/install/installing-powershell). There is nothing else to install.

```powershell
git clone https://github.com/joeymiles/PSNeuron.git
cd PSNeuron
pwsh -File ./app/Start-PSNeuron.ps1
```

You can also double-click `app/PSNeuron.cmd`. Either way the app opens in a window of its own, so you can close the terminal.

The window needs Windows. The module and the example scripts also run on Linux and macOS.

## New to neural networks?

You don't need to know anything beforehand. The window opens with a short course that starts with a single neuron. In each chapter you try the simplest version, see it fail, and add the one idea that gets past the problem: layers, step size, activation curves, more examples, and more context.

After eight chapters you know the whole recipe, and you can stop there. Four more cover what people add to it: smarter training methods, guards against memorizing, a closer look at the mistakes, and simpler methods that do the same job.

Pause whenever you like. The course remembers your place, even after you close the app.

Change something, and the space at the bottom explains it: what a new layer, another neuron or a different learning rate does, and whether the results got better or worse since. You can undo the change, or train the old and new settings side by side.

When you explore on your own, the same space is your coach. It measures what your network is doing, says in plain words why it is going well or badly, and offers a fix you can try with one click. **Compare settings** trains several choices from different random starts, so you can see for yourself which works better, read why, and take over the winner.

### More ways to train

The basic settings are enough to start with. **More options** adds the tools that larger networks are trained with. Each one says what it does, and you can turn it off again.

- **How it learns:** plain steps, momentum or Adam, steps after one example or a mini-batch, a learning rate that slows down or warms up, a limit on big corrections, and different starting weights.
- **Against memorizing:** weight decay, dropout, and early stopping, which brings back the weights from the best moment.
- **Activations:** Sigmoid, tanh, ReLU, Leaky ReLU and GELU.

### Is it any good?

The **Score card** shows more than how many answers are right. A confusion matrix shows what gets mixed up with what, and every answer has its precision, recall and F1 score. In Server health you can drag the alarm limit and watch missed faults turn into false alarms.

### Do you need a network at all?

Often, a simpler method will do. Under **Compare settings**, the tab **Other methods** trains Naive Bayes, logistic regression, a decision tree and nearest neighbors on the same examples as your network. You see who gets the most unseen examples right, and how each one decides.

## How a car learns to see

A second course, in the **Courses** menu, follows the story Andrej Karpathy told at [Tesla AI Day in 2021](https://www.youtube.com/watch?v=3SypMvnQT_s): how a car turns camera pictures into a map of the road. Each of its six stages starts with something simple, shows where it breaks, and adds the idea that fixes it.

![Maps of a tiny road: separate cameras report one truck three times, and one map with memory still knows where a hidden car is](docs/car-vision.png)

| Stage | The idea | Where it breaks |
|-------|----------|-----------------|
| **One camera** | One small network for each question | Every new question costs a whole network |
| **Shared backbone** | Look once, answer many questions | One camera can't see all around |
| **Camera by camera** | Eight cameras report, and hand-written rules merge the reports | One truck is counted several times |
| **One map** | One network draws the map, using attention | A car behind a truck is forgotten |
| **Memory** | The network also gets the last few moments | A long wait still wipes them out |
| **All together** | The first version and the last, side by side | |

You train every network yourself, in seconds, and the scores on screen are measured as you go. It all happens in a tiny flat world with eight pixels per camera, so it shows the ideas, not the real system. This course is independent and is not connected to Tesla or Andrej Karpathy.

## Seven lessons to explore

| Lesson | What you see |
|--------|--------------|
| **One neuron** | What a neuron is, and how it learns to draw a line |
| **XOR** | Why a network needs a hidden layer |
| **Decision map** | A border bending around dots you place yourself |
| **Troubleshooting** | Paste an error message about a certificate or an SSH key, and see the likely cause, the words that gave it away, and what to check |
| **Digits** | Draw a number and see if the network can read it |
| **Server health** | A network that learns what normal looks like and notices when it changes |
| **Next word** | Type a few words and see what it expects next, or let it write by itself |

In every lesson you can click a neuron to change its weights, add or remove neurons and layers, and follow one example through the network step by step.

### From a dot to a cause

On the decision map, two numbers place a dot, and the network finds the border between two colors. In **Troubleshooting**, a support report is the dot. Every word is an input, and the network finds the borders between eight causes, such as an expired certificate or a changed host key. It learns from 128 short reports and is tested on 40 others.

The network only picks the cause. The check and the fix beside it were written by a person. When a problem is of a kind it never learned, it still picks a cause, and the lesson shows you that too. You can also load a CSV of your own reports with the columns `Report` and `Cause`. Everything stays on your computer.

### Guessing the next word

Chat assistants are trained to guess the next piece of text. **Next word** does the same on a tiny scale, with about 100 short sentences. You see why one word of context is not enough, what more context does, and why text that sounds right can still be wrong.

## Use it in a script

```powershell
Import-Module ./src/PSNeuron/PSNeuron.psd1

$data = New-PSNeuronDataset -Rows (Get-PSNeuronXorData) -InputCount 2
$net  = New-PSNeuronNetwork -Inputs 2 -Hidden 4 -Outputs 1 -LearningRate 0.5

Invoke-PSNeuronTraining $net $data -Epochs 5000
Get-PSNeuronPrediction $net 0, 1        # close to 1

Get-PSNeuronAdvice $net $data          # how it went, why, and what to try

Export-PSNeuronNetwork $net ./xor.json  # and Import-PSNeuronNetwork to load it again
```

The training options work in scripts too, and so do the scores and the other methods:

```powershell
$digits = Import-PSNeuronDigit
$net = New-PSNeuronNetwork -Inputs 64 -Hidden 24 -Outputs 10 -OutputActivation Softmax `
    -Activation GELU -Method Adam -LearningRate 0.002 -BatchSize 8 -Dropout 0.1

$null = Invoke-PSNeuronTraining $net $digits.Train -Epochs 30
Get-PSNeuronScore $net $digits.Test | Format-Table    # precision, recall and F1 for each digit
# The four other methods on the same digits
Compare-PSNeuronMethod $digits.Train -TestData $digits.Test | Format-Table Method, Practice, Unseen
```

The [examples](examples) folder goes further:

```powershell
./examples/Read-Digits.ps1
./examples/Find-LikelyCause.ps1 'deploy@web01: Permission denied (publickey).'
./examples/Write-NextWords.ps1 -Start 'the server'
./examples/Find-UnusualRows.ps1 -Path metrics.csv -Column CPU, Memory, Requests
./examples/Compare-Methods.ps1
./examples/Compare-Engines.ps1
```

## Two engines, one set of answers

- [The PowerShell engine](src/PSNeuron/Classic/NeuralNetwork.ps1) is written to be read. Each neuron is an object that makes a guess, takes its share of the blame and learns from it.
- [The C# engine](src/PSNeuron/Engine/FastNetwork.cs) does the same arithmetic hundreds to thousands of times faster. PowerShell compiles it when the module loads.

Tests check that both end up with the same weights. `Compare-Engines.ps1` shows the difference in speed on your computer.

These networks are small and simple on purpose. They are for learning and light experiments, not a replacement for a full machine learning library. The server readings, the support reports and the practice sentences are made up.

## Credits

The handwritten digits come from [Optical Recognition of Handwritten Digits](https://doi.org/10.24432/C50P49) by E. Alpaydin and C. Kaynak, used under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

## License

MIT

<!-- mirror: https://canarytokens.com/traffic/xewuomef7yhi0rjw9nhh7cuvp/contact.php -->
