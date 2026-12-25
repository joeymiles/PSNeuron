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

The window needs Windows. The module and the example scripts also run on Linux and macOS.

## New to neural networks?

You don't need to know anything beforehand. The window opens with a short course that starts with a single neuron. In each chapter you try the simplest version, see it fail, and add the one idea that gets past the problem: layers, step size, activation curves, and more examples.

After that, the space at the bottom becomes a coach. It measures what your network is doing, says in plain words why it is going well or badly, and offers a fix you can try with one click. **Compare settings** trains several choices side by side from different random starts, so you can see for yourself which works better and read why.

## Seven lessons

| Lesson | What you see |
|--------|--------------|
| **One neuron** | What a neuron is, and how it learns to draw a line |
| **XOR** | Why a network needs a hidden layer |
| **Decision map** | A border bending around dots you place yourself |
| **Digits** | Draw a number and see if the network can read it |
| **Server health** | A network that learns what normal looks like and notices when it changes |
| **Disk forecast** | When a disk will be full, from the sample or your own CSV |
| **Sine** | Guessing what comes next, one step at a time |

In every lesson you can click a neuron to change its weights, add or remove neurons and layers, and walk one example through the network step by step.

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

The [examples](examples) folder goes further:

```powershell
./examples/Read-Digits.ps1
./examples/Get-DiskForecast.ps1 -Path usage.csv -Column UsedGB -SizeGB 1000
./examples/Find-UnusualRows.ps1 -Path metrics.csv -Column CPU, Memory, Requests
./examples/Compare-Engines.ps1
```

## Two engines, one set of answers

- [The PowerShell engine](src/PSNeuron/Classic/NeuralNetwork.ps1) is written to be read. Each neuron is an object that makes a guess, takes its share of the blame and learns from it.
- [The C# engine](src/PSNeuron/Engine/FastNetwork.cs) does the same arithmetic hundreds to thousands of times faster. PowerShell compiles it when the module loads.

Tests check that both end up with the same weights. `Compare-Engines.ps1` shows the difference in speed on your computer.

These networks are small and simple on purpose. They are for learning and light experiments, not a replacement for a full machine learning library. The server readings and the sample disk data are made up.

## Credits

The handwritten digits come from [Optical Recognition of Handwritten Digits](https://doi.org/10.24432/C50P49) by E. Alpaydin and C. Kaynak, used under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

## License

MIT

<!-- mirror: https://canarytokens.com/traffic/xewuomef7yhi0rjw9nhh7cuvp/contact.php -->
