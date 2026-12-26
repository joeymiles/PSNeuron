# The main window. Start-PSNeuron.ps1 opens it.
param([string]$Lesson, [switch]$CarCourse, [switch]$SmokeTest, $Splash)
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot '..' 'src' 'PSNeuron' 'PSNeuron.psd1')
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
if (-not ('PSNeuron.Ui.Theme' -as [type])) {
    $references = @(
        'System.Windows.Forms', 'System.Windows.Forms.Primitives', 'System.Drawing', 'System.Drawing.Common', 'System.Drawing.Primitives',
        'System.ComponentModel.Primitives', 'System.ComponentModel.TypeConverter', 'System.Collections', 'System.Linq',
        'System.Runtime', 'System.Runtime.InteropServices', 'System.Text.RegularExpressions', 'Microsoft.Win32.Primitives'
    ) + @(Get-ChildItem -Path (Join-Path $PSHOME 'System.Private.Windows*.dll') | ForEach-Object FullName)
    Add-Type -Path (Get-ChildItem (Join-Path $PSScriptRoot 'Ui' '*.cs')).FullName -ReferencedAssemblies $references -CompilerOptions '-optimize+' -IgnoreWarnings -WarningAction SilentlyContinue
}
$screen = [Drawing.Graphics]::FromHwnd([IntPtr]::Zero)
# On a small screen, or one set to a large scale, everything gets a little smaller so that it all fits.
$area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
[PSNeuron.Ui.Theme]::Start([math]::Max(0.8, [math]::Min($screen.DpiX / 96, [math]::Min($area.Width / 1180, $area.Height / 800))))
$screen.Dispose()
$theme = [PSNeuron.Ui.Theme]
function Px([double]$v) { $theme::Px($v) }

$app = @{
    LessonName = $null; Lesson = $null; Net = $null; Data = $null; Test = $null; Hidden = @(); Sample = 0; Values = $null
    Running = $false; Owed = 0.0; Frame = 0; Clock = [Diagnostics.Stopwatch]::StartNew(); LastTick = 0.0; Rate = 0.0
    Classic = $null; Order = $null; Position = 0; Touched = $false; Moved = ''; Random = [Random]::new(); Walk = $null; WalkAt = 0; Loading = $false
    BestUnseen = $null; Unseen = 0.0; Text = $null; TextLesson = $null; Writing = 0; Wrote = $false; Reports = $null; Report = $null; Other = -1; Places = $null; Own = $null; Shown = $null; Change = $null; Bookmark = $null; Reached = 0; Finished = $false; Course = $null; Seen = @{}; Compared = $null; Scored = $false; Options = [PSNeuron.TrainingOptions]::new(); PlainRate = 0.5; StopAfter = 0; Whole = $null; Check = $null; Spot = $null; StepEpoch = 0; StepNet = $null; Plain = 0.0; Advice = $null; Heard = $null; Hold = $false; GuideKey = $null
    OldButtons = [Collections.Generic.List[object]]::new()
}
. (Join-Path $PSScriptRoot 'Lessons.ps1')
. (Join-Path $PSScriptRoot 'Explain.ps1')
. (Join-Path $PSScriptRoot 'Coach.ps1')
. (Join-Path $PSScriptRoot 'Change.ps1')
. (Join-Path $PSScriptRoot 'Options.ps1')
. (Join-Path $PSScriptRoot 'Scores.ps1')
. (Join-Path $PSScriptRoot 'Methods.ps1')
. (Join-Path $PSScriptRoot 'Course.ps1')
. (Join-Path $PSScriptRoot 'CarVision.ps1')

# ---- window ----------------------------------------------------------------

$form = [Windows.Forms.Form]@{
    Text = 'PSNeuron'; BackColor = $theme::Back; ForeColor = $theme::Text; Font = $theme::Body
    AutoScaleMode = 'None'; StartPosition = 'CenterScreen'; KeyPreview = $true
}
$form.ClientSize = [Drawing.Size]::new([math]::Min((Px 1280), $area.Width - (Px 20)), [math]::Min((Px 820), $area.Height - (Px 50)))
$form.MinimumSize = [Drawing.Size]::new([math]::Min((Px 1160), $area.Width), [math]::Min((Px 760), $area.Height))
$form.Icon = $theme::MakeIcon()
$form.add_HandleCreated({ $theme::DarkTitleBar($form) })

function New-Button([string]$Text, [scriptblock]$OnClick, $Parent, [switch]$Primary, [switch]$Tab) {
    $b = [PSNeuron.Ui.FlatButton]@{ Text = $Text; Primary = $Primary; Tab = $Tab }
    $b.add_Click($OnClick)
    $Parent.Controls.Add($b)
    $b
}
function New-Label([string]$Text, $Parent, $Font = $theme::Small, $Color = $theme::Text2) {
    $l = [Windows.Forms.Label]@{ Text = $Text; Font = $Font; ForeColor = $Color; BackColor = $Parent.BackColor; TextAlign = 'MiddleLeft'; UseMnemonic = $false }
    $Parent.Controls.Add($l)
    $l
}
function Invoke-Button($Button) { [Windows.Forms.Control].GetMethod('OnClick', [Reflection.BindingFlags]'NonPublic,Instance').Invoke($Button, @(, [EventArgs]::Empty)) }
function New-Choice([string[]]$Items, [scriptblock]$OnChange, $Parent, [string]$Name) {
    $c = [PSNeuron.Ui.Choice]@{ Items = $Items; AccessibleName = $Name }
    $c.add_SelectedIndexChanged($OnChange)
    $Parent.Controls.Add($c)
    $c
}

$header = [PSNeuron.Ui.Header]::new()
$form.Controls.Add($header)
$tabs = [ordered]@{}
foreach ($name in $lessons.Keys) {
    $tabs[$name] = New-Button $lessons[$name].Tab { Switch-Lesson $this.Tag } $header -Tab
    $tabs[$name].Tag = $name
}
$btnCourse = New-Button 'Courses' { Show-CourseMenu } $header
$btnHelp = New-Button 'Help' { Show-Help } $header

$network = [PSNeuron.Ui.NetworkView]@{ AccessibleName = 'Network' }
$lossView = [PSNeuron.Ui.LossView]@{ AccessibleName = 'Loss over time' }
$view = @{
    Map = [PSNeuron.Ui.MapView]::new(); Words = [PSNeuron.Ui.WordView]::new(); Fault = [PSNeuron.Ui.CauseView]::new()
    Digits = [PSNeuron.Ui.DigitView]::new(); Health = [PSNeuron.Ui.HealthView]::new()
}
$stage = [Windows.Forms.Panel]@{ BackColor = $theme::Surface }
$guide = [PSNeuron.Ui.GuidePanel]::new()
$guideButtons = [Collections.Generic.List[object]]::new()
$form.Controls.AddRange(@($network, $lossView, $stage, $guide))
foreach ($v in $view.Values) { $v.Visible = $false; $stage.Controls.Add($v) }
$lessonButtons = [Collections.Generic.List[object]]::new()

$minus = [string][char]0x2212
$side = [Windows.Forms.Panel]@{ BackColor = $theme::Surface }
$form.Controls.Add($side)
$btnTrain = New-Button 'Train' { if ($app.Running) { Stop-Training } else { Start-Training } } $side -Primary
$btnStep = New-Button 'Step' { Invoke-Step } $side
$btnReset = New-Button 'Reset' { Reset-Network; Set-Note 'Fresh start' 'New random weights. The network knows nothing again. The gray line in the graph is the run before.' } $side
$sldSpeed = [PSNeuron.Ui.Slider]@{ Caption = 'Speed (epochs per second)'; Format = 'N0'; Steps = [double[]](1, 3, 10, 30, 100, 300, 1000, 1e9); Value = 100; AccessibleName = 'Speed' }
$sldRate = [PSNeuron.Ui.Slider]@{ Caption = 'Learning rate'; Steps = [double[]](0.001, 0.002, 0.005, 0.01, 0.02, 0.05, 0.1, 0.2, 0.5, 1, 2, 5); Value = 0.5; AccessibleName = 'Learning rate' }
$side.Controls.AddRange(@($sldSpeed, $sldRate))
$sldSpeed.add_ValueChanged({ Update-SpeedFormat; Set-Note 'Speed' 'This only sets how fast you watch. It doesn''t change what the network learns.' })
$sldRate.add_ValueChanged({
        $before = Get-Setup
        $app.Net.LearningRate = $sldRate.Value
        $app.Classic = $null
        Set-Note "Learning rate $($sldRate.Value)" 'This sets how far each correction moves the weights. Too small and learning takes forever. Too big and it steps over the answer. It works from the next epoch on.'
        Show-RateChange $before
    })
$lblActivation = New-Label 'Activation' $side
$cmbActivation = New-Choice @('Sigmoid', 'tanh', 'ReLU', 'Leaky ReLU', 'GELU') {
    if ($app.Loading) { return }
    $before = Get-Setup
    $app.Net.Activation = $cmbActivation.SelectedItem
    if ($app.Moved -ne 'Weights') { $app.Moved = 'Activation' }
    $app.Classic = $null
    $app.Seen.Activation = $true
    Update-Everything
    Set-Note $cmbActivation.SelectedItem ($(if ($app.Hidden.Count) { $activationNotes[$cmbActivation.SelectedItem] } else { 'This curve is for hidden neurons, and this network has none yet. Add a layer to see it at work.' }))
    Show-ActivationChange $before
} $side 'Activation'
$lblEngine = New-Label 'Engine' $side
$cmbEngine = New-Choice @('C# (fast)', 'PowerShell') {
    $app.Classic = $null
    if ($cmbEngine.SelectedIndex -eq 1 -and -not (Test-ClassicFits)) {
        $cmbEngine.SelectedIndex = 0
        Set-Note 'Still the C# engine' "The readable engine only takes plain steps, one after every example. Now on: $(Format-Options $app.Options $app.StopAfter). Go back to the usual settings in More options to use it."
        return
    }
    $app.Order = $null
    if ($cmbEngine.SelectedIndex -eq 1) { Set-Note 'PowerShell engine' 'The same arithmetic, one neuron at a time, in code you can read: src/PSNeuron/Classic/NeuralNetwork.ps1. Compare the epochs per second.' }
    else { Set-Note 'C# engine' 'The same arithmetic, compiled, and done several weights at a time.' }
} $side 'Engine'
$lblLayers = New-Label 'Hidden layers (0 to 3)' $side
$btnAddLayer = New-Button '+ layer' { Set-HiddenLayers (@($app.Hidden) + 4) 'Added a layer' 'It starts with random weights, so the answers change until you train again.' } $side
$btnDropLayer = New-Button "$minus layer" {
    Set-HiddenLayers @($app.Hidden | Select-Object -SkipLast 1) 'Removed a layer' 'Fewer layers can only draw simpler shapes.'
} $side
$layerRows = foreach ($i in 0..2) {
    $row = @{
        Label = New-Label '' $side $theme::Mono $theme::Text
        Less  = New-Button $minus { Set-Neurons $this.Tag -1 } $side
        More  = New-Button '+' { Set-Neurons $this.Tag 1 } $side
    }
    $row.Less.Tag = $i; $row.More.Tag = $i
    $row
}
$btnCompare = New-Button 'Compare settings' { Show-Compare } $side
$btnOptions = New-Button 'More options' { Show-Options } $side
$btnScores = New-Button 'Score card' { Show-Scores } $side
$lblStats = New-Label '' $side $theme::Mono $theme::Text
$btnWalk = New-Button 'Follow one example' { if ($app.Walk) { Stop-Walk } else { Start-Walk } } $side
$btnBack = New-Button '<' { Move-Sample -1 } $side
$btnNext = New-Button '>' { Move-Sample 1 } $side
$note = [PSNeuron.Ui.NoteCard]::new()
$lblWeights = New-Label '' $side $theme::Bold $theme::Text
$weightList = [PSNeuron.Ui.WeightList]::new()
$side.Controls.AddRange(@($note, $weightList))

$menu = [PSNeuron.Ui.Choice]::DarkMenu()
$null = $menu.Items.Add('Randomize this neuron', $null, { Edit-Neuron Randomize })
$null = $menu.Items.Add('Set its bias to 0', $null, { Edit-Neuron ClearBias })

$courseMenu = [PSNeuron.Ui.Choice]::DarkMenu()

$tips = [Windows.Forms.ToolTip]@{ AutoPopDelay = 9000; InitialDelay = 500 }
foreach ($t in @(
        @($btnTrain, 'Start or stop training. Esc stops.'), @($btnStep, 'Train for one epoch. Space does the same.')
        @($btnReset, 'Start again with new random weights. R does the same.'), @($sldRate, 'How far each nudge goes. Too high overshoots, too low crawls.')
        @($cmbActivation, 'The curve each hidden neuron applies to its sum.'), @($cmbEngine, 'Both do the same arithmetic.')
        @($btnWalk, 'Follow one example through the network, step by step. The arrows pick another example.'), @($btnBack, 'Previous example'), @($btnNext, 'Next example'), @($btnCourse, 'Two courses. Your place is kept when you pause.')
        @($sldSpeed, 'How fast you watch it train. It makes no difference to what it learns.'), @($btnCompare, 'Trains several choices side by side and shows which works best, and why.')
        @($btnOptions, 'Momentum, Adam, weight decay, dropout, stopping early and more. The number says how many are on.'), @($btnScores, 'Shows which answers get mixed up, with precision, recall and F1.')
        @($btnAddLayer, 'Put another row of neurons before the answer.'), @($btnDropLayer, 'Take away the last hidden layer.'))) {
    $tips.SetToolTip($t[0], $t[1])
}
foreach ($name in $tabs.Keys) { $tips.SetToolTip($tabs[$name], $lessons[$name].Kind) }

function Set-Layout {
    $w = $form.ClientSize.Width; $h = $form.ClientSize.Height
    if ($w -lt 200 -or $h -lt 200) { return }
    $top = Px 54; $sideWidth = Px 330; $gap = Px 8
    $header.SetBounds(0, 0, $w, $top)
    $x = Px 168
    foreach ($b in $tabs.Values) {
        $width = [Windows.Forms.TextRenderer]::MeasureText($b.Text, $theme::Body).Width + (Px 22)
        $b.SetBounds($x, (Px 10), $width, (Px 34)); $x += $width + (Px 2)
    }
    $btnHelp.SetBounds($w - (Px 78), (Px 11), (Px 66), (Px 32))
    $btnCourse.SetBounds($w - (Px 170), (Px 11), (Px 84), (Px 32))
    $side.SetBounds($w - $sideWidth, $top, $sideWidth, $h - $top)
    $main = $w - $sideWidth - $gap
    $lossHeight = Px 232
    $upper = $h - $top - $lossHeight - $gap
    $netWidth = [int](($main - $gap) * 0.53)
    $network.SetBounds(0, $top, $netWidth, $upper)
    $stage.SetBounds($netWidth + $gap, $top, $main - $gap - $netWidth, $upper)
    $lossWidth = [int]($main * 0.27)
    $lossView.SetBounds(0, $top + $upper + $gap, $lossWidth, $lossHeight)
    $guide.SetBounds($lossWidth + $gap, $top + $upper + $gap, $main - $gap - $lossWidth, $lossHeight)
    Set-GuideLayout
    $bar = if ($lessonButtons.Count) { Px 48 } else { 0 }
    foreach ($v in $view.Values) { $v.SetBounds(0, 0, $stage.Width, $stage.Height - $bar) }
    if ($bar) {
        # Every button gets its own text's width and an equal share of the space left over.
        $widths = @($lessonButtons | ForEach-Object { [Windows.Forms.TextRenderer]::MeasureText($_.Text, $theme::Body).Width })
        $spare = [math]::Max(0.0, ($stage.Width - (Px 32) - (Px 6) * ($widths.Count - 1) - ($widths | Measure-Object -Sum).Sum) / $widths.Count)
        $x = Px 16
        for ($i = 0; $i -lt $widths.Count; $i++) { $lessonButtons[$i].SetBounds($x, $stage.Height - (Px 42), [int]($widths[$i] + $spare), (Px 32)); $x += [int]($widths[$i] + $spare) + (Px 6) }
    }

    $m = Px 14; $full = $sideWidth - 2 * $m; $y = Px 14
    $btnTrain.SetBounds($m, $y, (Px 138), (Px 36)); $btnStep.SetBounds($m + (Px 146), $y, (Px 74), (Px 36)); $btnReset.SetBounds($m + (Px 228), $y, (Px 74), (Px 36))
    $y += Px 46
    $sldSpeed.SetBounds($m, $y, $full, (Px 38)); $y += Px 42
    $sldRate.SetBounds($m, $y, $full, (Px 38)); $y += Px 42
    $half = [int](($full - (Px 10)) / 2)
    $lblActivation.SetBounds($m, $y, $half, (Px 18)); $lblEngine.SetBounds($m + $half + (Px 10), $y, $half, (Px 18)); $y += Px 20
    $cmbActivation.SetBounds($m, $y, $half, (Px 26)); $cmbEngine.SetBounds($m + $half + (Px 10), $y, $half, (Px 26)); $y += Px 36
    $lblLayers.SetBounds($m, $y, (Px 130), (Px 26)); $btnDropLayer.SetBounds($m + $full - (Px 140), $y, (Px 66), (Px 26)); $btnAddLayer.SetBounds($m + $full - (Px 68), $y, (Px 68), (Px 26)); $y += Px 30
    for ($i = 0; $i -lt 3; $i++) {
        $on = $i -lt $app.Hidden.Count
        foreach ($c in $layerRows[$i].Values) { $c.Visible = $on }
        if (-not $on) { continue }
        $layerRows[$i].Label.SetBounds($m + (Px 8), $y, (Px 180), (Px 24))
        $layerRows[$i].Less.SetBounds($m + $full - (Px 68), $y, (Px 32), (Px 24)); $layerRows[$i].More.SetBounds($m + $full - (Px 32), $y, (Px 32), (Px 24))
        $y += Px 27
    }
    $btnCompare.SetBounds($m, $y + (Px 2), (Px 112), (Px 28)); $btnOptions.SetBounds($m + (Px 118), $y + (Px 2), (Px 108), (Px 28)); $btnScores.SetBounds($m + (Px 232), $y + (Px 2), $full - (Px 232), (Px 28)); $y += Px 38
    $lblStats.SetBounds($m, $y, $full, (Px 56)); $y += Px 60
    $note.SetBounds($m, $y, $full, (Px 122)); $y += Px 130
    $btnWalk.SetBounds($m, $y, $full - (Px 84), (Px 28)); $btnBack.SetBounds($m + $full - (Px 78), $y, (Px 36), (Px 28)); $btnNext.SetBounds($m + $full - (Px 36), $y, (Px 36), (Px 28)); $y += Px 36
    $lblWeights.SetBounds($m, $y - (Px 2), $full, (Px 20)); $y += Px 24
    $weightList.SetBounds($m, $y, $full, [math]::Max((Px 60), $side.Height - $y - (Px 10)))
}

# ---- state -----------------------------------------------------------------

function Set-Note([string]$Heading, [string]$Text, [switch]$Good) {
    $note.Heading = $Heading
    $note.Edge = if ($Good) { $theme::Green } else { $theme::Red }
    $note.Note = $Text
}

function Update-SpeedFormat { $sldSpeed.Format = if ($sldSpeed.Value -ge 1e9) { "'as fast as it can'" } else { 'N0' }; $sldSpeed.Invalidate() }

function Update-Sample {
    $null = $app.Net.Predict((Get-SampleInput))
    $app.Values = $app.Net.GetValues()
    $network.ShowValues($app.Values)
}

function Update-Stats {
    $loss = if ($app.Data) { $app.Net.Loss($app.Data) } else { 0 }
    # The graph has one point per epoch. When the loss moved without one, it shows where it is now.
    $h = $app.Net.LossHistory
    $lossView.Now = if ($app.Moved -and $app.Data -and $h.Count -and [math]::Abs($loss - $h[$h.Count - 1]) -gt [math]::Max(0.00005, 0.01 * $h[$h.Count - 1])) { $loss } else { [double]::NaN }
    $lossView.Invalidate()
    $lines = @('Epoch {0:N0}' -f $app.Net.Epoch; $(if ($app.Data) { 'Loss  {0:F6}{1}' -f $loss, $(if ($app.Options.Schedule -ne 'Steady') { "   rate $($app.Net.CurrentRate.ToString('0.######'))" }) } else { 'No examples yet' }))
    $part = Get-EpochPart
    if ($part) { $lines[0] += ' and {0}' -f (Format-Share $part) }
    if ($app.Running -and $app.Rate -ge 0.5) { $lines[0] += '   {0:N0}/s' -f $app.Rate }
    if ($app.Lesson.Score -and $app.Data) { $lines += '{0} {1:P1}' -f $app.Lesson.Score, $app.Net.Accuracy($(if ($app.Test) { $app.Test } else { $app.Data })) }
    $text = $lines -join "`n"
    if ($lblStats.Text -ne $text) { $lblStats.Text = $text }
}

function Update-Weights {
    if ($weightList.IsBusy) { return }
    $l = $network.SelectedLayer; $n = $network.SelectedIndex
    $size = $app.Net.GetSizes()[$l - 1]
    $app.Shown = $null
    if ($l -eq 1 -and $app.Lesson.OnlyActive) {
        # With an input for every word, only the ones that are on matter now. The bias goes last.
        $all = $app.Net.GetNeuronWeights(0, $n)
        $app.Shown = @(for ($i = 0; $i -lt $size; $i++) { if ($app.Values[0][$i]) { $i } }) + $size
        $weightList.SetWeights([string[]]@(foreach ($i in $app.Shown) { if ($i -eq $size) { 'bias' } else { $app.Lesson.InputNames[$i] } }), [float[]]$all[$app.Shown])
        $text = if ($app.Net.LayerCount -eq 1) { "Weights into '$($app.Lesson.OutputNames[$n])'" } else { "Weights into H1.$($n + 1), for the words in use" }
        if ($lblWeights.Text -ne $text) { $lblWeights.Text = $text }
        return
    }
    $names = @(for ($i = 0; $i -lt $size; $i++) {
            if ($l -gt 1) { "H$($l - 1).$($i + 1)" } elseif ($app.Lesson.InputNames) { $app.Lesson.InputNames[$i] } else { "px $([math]::Floor($i / 8) + 1),$($i % 8 + 1)" }
        }) + 'bias'
    $weightList.SetWeights($names, $app.Net.GetNeuronWeights($l - 1, $n))
    $text = if ($l -eq $app.Net.LayerCount) { "Weights into $(Get-NeuronName $l $n)" } else { "Weights into H$l.$($n + 1) (layer $l, neuron $($n + 1))" }
    if ($lblWeights.Text -ne $text) { $lblWeights.Text = $text }
}

function Update-LossLine {
    $w = $app.Net.Watch
    $lossView.SetHistory($app.Net.LossHistory)
    if ($w) { $lossView.SetCheck($w.History, $w.BestEpoch) } else { $lossView.SetCheck($null, 0) }
}

function Update-Everything {
    # Each step below runs the network, so the sample goes last: its values are the ones on show.
    Update-Sample
    Update-LessonView -Full
    Update-Stats
    Update-Weights
    Update-LossLine
    if (-not $app.Course) { Update-Curve }
}

function Select-Neuron([int]$Layer, [int]$Index) {
    $network.SelectedLayer = $Layer
    $network.SelectedIndex = $Index
    $weightList.Selected = -1
    Update-Weights
    if (-not $app.Course -or (Get-CourseStep).Curve) { Update-Curve }
    $network.Invalidate()
}

function New-Network {
    $sizes = @{ Inputs = $app.Lesson.InputNames ? $app.Lesson.InputNames.Count : 64; Outputs = $app.Lesson.OutputNames.Count }
    if ($app.Hidden.Count) { $sizes.Hidden = [int[]]$app.Hidden }
    $net = New-PSNeuronNetwork @sizes -Activation $cmbActivation.SelectedItem -OutputActivation $app.Lesson.Output -LearningRate $sldRate.Value
    $net.UseOptions($app.Options)
    if ($app.Options.Start -ne 'Xavier') { $net.Reset($net.Seed) }
    if ($app.StopAfter -and $app.Check) { $net.Watch = [PSNeuron.EarlyStop]::new($app.Check, $app.StopAfter) }
    $net
}

function Use-Network($Net) {
    Stop-Walk
    $app.Net = $Net
    $app.Classic = $null
    $app.Order = $null
    $app.Touched = $false
    $app.Moved = ''
    $app.Predict = [Delegate]::CreateDelegate([Func[float[], float[]]], $Net, 'Predict')
    $network.InputNames = $app.Lesson.InputNames
    $network.OutputNames = $app.Lesson.OutputNames
    $network.InputPicture = [int]$app.Lesson.InputPicture
    $network.OnlyActive = [bool]$app.Lesson.OnlyActive
    $network.Connect($Net.GetSizes(), [Delegate]::CreateDelegate([Func[float[][]]], $Net, 'CloneWeights'))
    for ($i = 0; $i -lt $app.Hidden.Count; $i++) {
        $layerRows[$i].Label.Text = "Layer $($i + 1): $($app.Hidden[$i]) neuron$(if ($app.Hidden[$i] -ne 1) { 's' })"
        $layerRows[$i].Less.Enabled = $app.Hidden[$i] -gt 1
        $layerRows[$i].More.Enabled = $app.Hidden[$i] -lt 32
    }
    $btnAddLayer.Enabled = $app.Hidden.Count -lt 3
    $btnDropLayer.Enabled = $app.Hidden.Count -gt 0
    $view.Health.Clear()
    $app.HealthLimit = 0
    $app.BestUnseen = $null
    $app.Places = $null
    Set-Layout
    $network.SelectedLayer = 1
    $network.SelectedIndex = 0
    Update-Sample
    Select-Neuron 1 0
    Update-Everything
    Update-Coach -Now
}

function Reset-Network { $app.Change = $null; Stop-Training; $lossView.KeepAsEarlier(); Use-Network (New-Network) }

function Set-HiddenLayers([int[]]$Hidden, [string]$Heading, [string]$Text) {
    # A new shape means a new network, so its graph starts over and the old line stays as the gray one.
    Stop-Training
    $before = Get-Setup
    $lossView.KeepAsEarlier()
    $old = $app.Net
    $app.Hidden = @($Hidden)
    $new = New-Network
    $new.CopyOverlap($old)
    Use-Network $new
    Set-Note $Heading $Text
    if ($before.Hidden.Count -ne $app.Hidden.Count) { Show-LayerChange $before }
    else { foreach ($i in 0..2) { $by = $app.Hidden[$i] - $before.Hidden[$i]; if ($by) { Show-NeuronChange $before $i $by } } }
}

function Set-Neurons([int]$Layer, [int]$By) {
    $hidden = [int[]]@($app.Hidden)
    $hidden[$Layer] += $By
    if ($By -gt 0) { Set-HiddenLayers $hidden 'Added a neuron' 'Nothing listens to it yet, so the answers are the same as before. Train to put it to work.' }
    else { Set-HiddenLayers $hidden 'Removed a neuron' 'What is left keeps its weights, but may need more training to make up for it.' }
}

function Switch-Lesson([string]$Name) {
    # Looking at another lesson pauses the course. The way back is a button at the bottom.
    $paused = [bool]$app.Course
    if ($paused) { Stop-Course }
    Open-Lesson $Name
    if ($paused) { Set-Note 'The course is paused' 'Look around as long as you like. Continue course, at the bottom, takes you back to the same step.' }
}

function Open-Lesson([string]$Name) {
    $app.Change = $null
    Stop-Training
    Clear-Spot
    $form.Cursor = 'WaitCursor'
    $app.LessonName = $Name
    $app.Lesson = $lessons[$Name]
    $app.Whole = $null
    $hadOptions = Test-OptionsOn
    Clear-Options
    $app.Hidden = @($app.Lesson.Hidden)
    $app.Loading = $true
    $cmbActivation.SelectedItem = $app.Lesson.Activation
    $app.Loading = $false
    $sldRate.Value = $app.Lesson.LearningRate
    foreach ($k in $tabs.Keys) { $tabs[$k].Checked = $k -eq $Name }
    foreach ($b in $lessonButtons) { $stage.Controls.Remove($b); $b.Dispose() }
    $lessonButtons.Clear()
    foreach ($text in $app.Lesson.Buttons) { $lessonButtons.Add((New-Button $text { Invoke-LessonButton $this.Text } $stage)) }
    $app.Loading = $true
    try { Initialize-LessonData } finally { $app.Loading = $false }
    $sldSpeed.Value = $app.Lesson.Speed ?? 100; Update-SpeedFormat
    $view.Map.CanDraw = $Name -eq 'Dots'
    $view.Map.Hint = if ($Name -eq 'Dots') { 'Left-click: red dot.  Right-click: blue dot.' } else { 'Red side: answers 1.  Blue side: answers 0.' }
    $view.Health.Hint = 'Press Train first. Then pick a fault to see it react.'
    $view.Words.Hint = 'Type your own start, or press Write on'
    $view.Digits.Hint = 'Draw your own here. The network sees it as 8 x 8 squares.'
    $view.Digits.Clear()
    if ($Name -eq 'Digits') { $view.Digits.ShowSample($app.Test.Inputs[0]) }
    foreach ($k in $view.Keys) { $view[$k].Visible = $k -eq $app.Lesson.View }
    Use-Network (New-Network)
    $lossView.ForgetEarlier()
    Set-Note 'Look around' "Click any circle or line to see what it is doing. Press Train to let the network learn.$(if ($hadOptions) { ' More options are back to the usual settings.' })"
    $form.Cursor = 'Default'
}

# ---- training --------------------------------------------------------------

function Start-Training {
    if (-not $app.Data) { Set-Note 'Nothing to learn from' 'Add some dots first.'; return }
    Stop-Walk
    $app.Running = $true
    $app.Moved = ''
    if ($app.Net.Watch) { $app.Net.Watch.GoOn() }
    $app.Owed = 1
    $app.LastTick = $app.Clock.Elapsed.TotalSeconds
    $app.RateFrom = @($app.LastTick, $app.Net.Epoch)
    $btnTrain.Text = 'Stop'
    $network.Flowing = $true
    Update-Change
}

function Stop-ByItself {
    # The best weights are back, so the loss is no longer the one at the end of the line.
    Stop-Training
    $app.Moved = 'Stopped'
    $app.Change = $null
    Update-Everything
    if ($app.Spot) { $app.Spot.Spot = $true }
    if ($app.Course) { Update-CourseText } else { Update-Coach -Now }
    Set-Note "Stopped by itself at epoch $('{0:N0}' -f $app.Net.Epoch)" "The examples set aside went best at epoch $('{0:N0}' -f $app.Net.Watch.BestEpoch), so the weights from then are back. The violet line in the graph shows it."
}

function Stop-Training {
    if (-not $app.Running) { return }
    $app.Running = $false
    $btnTrain.Text = 'Train'
    $network.Flowing = $false
    Update-Everything
    $part = Get-EpochPart
    Set-Note $(if ($part) { "Stopped $(Format-Share $part) into epoch $('{0:N0}' -f ($app.Net.Epoch + 1))" } else { "Stopped at epoch $('{0:N0}' -f $app.Net.Epoch)" }) (Get-TrainingNote)
    Update-Coach -Now
    Update-Change
}

# How far the readable engine is into the next epoch. The fast one is too quick for that to matter.
function Get-EpochPart { if ($app.Order -and $app.Position -lt $app.Order.Count) { $app.Position / $app.Order.Count } else { 0 } }

function Invoke-Training([int]$MostEpochs, [double]$Milliseconds) {
    if ($cmbEngine.SelectedIndex -eq 0) { return $app.Net.TrainFor($app.Data, $MostEpochs, $Milliseconds) }
    # The readable engine learns from as many examples as fit in the time, then hands its weights back.
    if (-not $app.Classic) { $app.Classic = ConvertTo-PSNeuronClassic $app.Net }
    $until = $app.Clock.Elapsed.TotalMilliseconds + $Milliseconds
    $done = 0
    while ($done -lt $MostEpochs) {
        if (-not $app.Order -or $app.Order.Count -ne $app.Data.Count) { $app.Order = @(0..($app.Data.Count - 1) | Get-Random -Shuffle); $app.Position = 0 }
        while ($app.Position -lt $app.Order.Count) {
            $r = $app.Order[$app.Position++]
            $app.Classic.TrainSample($app.Data.Inputs[$r], $app.Data.Targets[$r])
            $app.Touched = $true
            if ($app.Clock.Elapsed.TotalMilliseconds -ge $until) { break }
        }
        $finished = $app.Position -ge $app.Order.Count
        if ($finished) {
            $app.Order = $null
            Copy-PSNeuronClassicWeight -From $app.Classic -To $app.Net
            $app.Net.RecordEpoch($app.Net.Loss($app.Data))
            $done++
        }
        if ($app.Clock.Elapsed.TotalMilliseconds -ge $until) { break }
    }
    Copy-PSNeuronClassicWeight -From $app.Classic -To $app.Net
    $done
}

function Invoke-Step {
    if ($app.Running) { return }
    if (-not $app.Data) { Set-Note 'Nothing to learn from' 'Add some dots first.'; return }
    Stop-Walk
    $app.Moved = ''
    $before = $app.Net.Loss($app.Data)
    if ($app.Net.Watch) { $app.Net.Watch.GoOn() }
    $form.Cursor = 'WaitCursor'
    $null = Invoke-Training 1 ([double]::MaxValue)
    $form.Cursor = 'Default'
    Update-Everything
    $after = $app.Net.LossHistory[$app.Net.LossHistory.Count - 1]
    $result = if ($after -lt $before) { 'The guesses got closer.' } else { 'The guesses got worse this time, which is common in single steps.' }
    Set-Note "Epoch $('{0:N0}' -f $app.Net.Epoch)" ('Tried {0} and nudged the weights {4}. Loss went from {1} to {2}. {3}' -f (Format-Examples), (Format-Loss $before), (Format-Loss $after), $result, (Format-Nudge))
    if ($app.Net.Watch -and $app.Net.Watch.Stopped) { Stop-ByItself; return }
    Update-Coach -Now
}

function Invoke-Frame {
    $app.Frame++
    foreach ($b in $app.OldButtons) { $b.Dispose() }
    $app.OldButtons.Clear()
    if ($app.Frame % 5 -eq 0) { Update-Course }
    # On a slow or very large screen, draw less often so buttons still answer at once.
    $drawing = $network.DrawTime + $lossView.DrawTime + $view[$app.Lesson.View].DrawTime
    $timer.Interval = [int][math]::Clamp($drawing, 25, 250)
    if ($app.Lesson.View -eq 'Health' -and $app.Frame % 15 -eq 0) { Add-Reading }
    if ($app.LessonName -eq 'Words' -and $app.Writing -gt 0 -and $app.Frame % 10 -eq 0) { Step-Writing }
    if (-not $app.Running) { return }
    $now = $app.Clock.Elapsed.TotalSeconds
    $app.Owed = [math]::Min(1e9, $app.Owed + $sldSpeed.Value * ($now - $app.LastTick))
    $app.LastTick = $now
    $most = [int][math]::Floor($app.Owed)
    if ($most -ge 1) {
        # The readable engine is slow enough to need most of the time between two pictures.
        $done = Invoke-Training $most $(if ($cmbEngine.SelectedIndex -eq 1) { 90 } else { 22 })
        # Work it could not finish in time is forgotten, so slowing down takes effect at once.
        $app.Owed = if ($done -lt $most) { 1.0 } else { $app.Owed - $done }
        if ($app.Net.Watch -and $app.Net.Watch.Stopped) { Stop-ByItself; return }
    }
    $slow = $app.Frame % 10 -eq 0
    Update-Sample
    if ($app.Lesson.View -ne 'Map' -or $app.Frame % 2 -eq 0) { Update-LessonView -Full:$slow }
    $network.Step()
    Update-LossLine
    if ($slow) {
        $app.Rate = ($app.Net.Epoch - $app.RateFrom[1]) / [math]::Max(0.001, $now - $app.RateFrom[0])
        $app.RateFrom = @($now, $app.Net.Epoch)
        Update-Stats
        Update-Weights
        Set-Note 'Training' (Get-TrainingNote)
        if (-not $app.Course) { Update-Curve }
        if ($app.Change) { Update-Change } elseif ($app.Frame % 30 -eq 0) { Update-Coach }
        if ($app.Net.LossHistory.Count -and [double]::IsNaN($app.Net.LossHistory[$app.Net.LossHistory.Count - 1])) {
            $advice = Get-PSNeuronAdvice $app.Net $app.Data
            Stop-Training
            Reset-Network
            Show-Advice $advice
            Set-Note 'It blew up' 'The weights grew without limit, so the network was reset. The coach below says why.'
        }
    }
}

# ---- walking through one example -------------------------------------------

function Start-Walk {
    Stop-Training
    Update-Sample
    $app.Walk = Get-WalkSteps
    $app.WalkAt = -1
    $btnWalk.Text = 'Stop following'
    Step-Walk
    $walkTimer.Start()
}

function Step-Walk {
    $app.WalkAt++
    if ($app.WalkAt -ge $app.Walk.Count) {
        Stop-Walk
        Set-Note 'That was one guess' "Training does this for every example, then works backwards from the mistake to decide which weights to nudge."
        return
    }
    $s = $app.Walk[$app.WalkAt]
    $network.WalkLayer = $s.Layer; $network.WalkIndex = $s.Index; $network.WalkFrom = $s.From
    $network.Invalidate()
    Set-Note "Step $($app.WalkAt + 1) of $($app.Walk.Count): $(Get-SampleLabel)" $s.Text
}

function Stop-Walk {
    if (-not $app.Walk) { return }
    $walkTimer.Stop()
    $app.Walk = $null
    $network.WalkLayer = -1
    $btnWalk.Text = 'Follow one example'
    $network.Invalidate()
}

function Move-Sample([int]$By) {
    Stop-Walk
    if ($app.LessonName -eq 'Health') { Add-Reading; return }
    if ($app.LessonName -eq 'Words') {
        $app.Sample = ($app.Sample + $By + $app.Whole.Count) % $app.Whole.Count
        $view.Words.Box.Text = $app.TextLesson.Starts[$app.Sample]
        Set-Note 'From its text' "In its sentences, the next word here is `"$($app.TextLesson.Names[[PSNeuron.FastNetwork]::Largest($app.Whole.Targets[$app.Sample])])`"."
        return
    }
    if (-not $app.Data) { return }
    $count = if ($app.Test) { $app.Test.Count } else { $app.Data.Count }
    $app.Sample = ($app.Sample + $By + $count) % $count
    if ($app.LessonName -eq 'Digits') { Show-TestDigit; if (-not $app.Course) { Update-Curve } } elseif ($app.LessonName -eq 'Fault') { Show-TestReport } else { Update-Sample }
    Set-Note 'Showing' "The network now shows $(Get-SampleLabel)."
}

# ---- editing and dialogs ---------------------------------------------------

function Edit-Neuron([string]$What) {
    $l = $network.SelectedLayer; $n = $network.SelectedIndex
    $before = Get-EditStart
    if ($What -eq 'Randomize') { $app.Net.RandomizeNeuron($l - 1, $n) } else { $app.Net.SetWeight($l - 1, $n, $app.Values[$l - 1].Count, 0) }
    $app.Classic = $null
    Update-Everything
    Set-Note 'Changed' (Get-NeuronNote $l $n)
    Show-EditChange $What $before
}

function Update-CourseMenu {
    $courseMenu.Items.Clear()
    if ($app.Bookmark -and -not $app.Course) {
        $null = $courseMenu.Items.Add("Continue: chapter $($app.Bookmark.Chapter + 1), step $($app.Bookmark.Step + 1)", $null, { Resume-Course })
        $null = $courseMenu.Items.Add('-')
    }
    for ($i = 0; $i -lt $chapters.Count; $i++) {
        $item = $courseMenu.Items.Add("$($i + 1). $($chapters[$i].Title)", $null, { Start-Course $this.Tag })
        $item.Tag = $i
        $item.Checked = $i -lt $app.Reached
        if ($item.Checked) { $item.Text += "   $([char]0x2713)" }
    }
    $null = $courseMenu.Items.Add('-')
    $null = $courseMenu.Items.Add('Second course: how a car learns to see', $null, { Show-CarCourse })
}

function Show-CourseMenu { Update-CourseMenu; $courseMenu.Show($btnCourse, 0, $btnCourse.Height) }

function Show-Help {
    $window = [Windows.Forms.Form]@{ Text = 'PSNeuron help'; BackColor = $theme::Surface; ClientSize = [Drawing.Size]::new((Px 600), (Px 560)); StartPosition = 'CenterParent'; AutoScaleMode = 'None'; MinimizeBox = $false; MaximizeBox = $false; ShowInTaskbar = $false; KeyPreview = $true; Icon = $form.Icon; MinimumSize = [Drawing.Size]::new((Px 380), (Px 300)) }
    $text = [Windows.Forms.TextBox]@{ Multiline = $true; ReadOnly = $true; ScrollBars = 'Vertical'; BorderStyle = 'None'; BackColor = $theme::Surface; ForeColor = $theme::Text; Font = $theme::Body; Text = ($helpText -replace "`r?`n", "`r`n"); Bounds = [Drawing.Rectangle]::new((Px 20), (Px 16), (Px 572), (Px 536)); Anchor = 'Top, Bottom, Left, Right'; TabStop = $false }
    $theme::DarkScrollBars($text)
    $window.Controls.Add($text)
    $window.add_HandleCreated({ $theme::DarkTitleBar($this) })
    $window.add_KeyDown({ if ($_.KeyCode -eq 'Escape') { $this.Close() } })
    $null = $window.ShowDialog($form)
    $window.Dispose()
}

# ---- events ----------------------------------------------------------------

$network.add_NodeClicked({ param($l, $i) Stop-Walk; Select-Neuron $l $i; Set-Note (Get-NeuronName $l $i) (Get-NeuronNote $l $i) })
$network.add_NodeMenu({ param($l, $i) Stop-Walk; Select-Neuron $l $i; $menu.Show([Windows.Forms.Cursor]::Position) })
$network.add_EdgeClicked({ param($l, $i, $f) Stop-Walk; Select-Neuron $l $i; $app.Seen.Edge = $true; $weightList.Selected = $(if ($app.Shown) { [array]::IndexOf($app.Shown, $f) } else { $f }); Set-Note 'This connection' (Get-WeightNote $l $i $f) })
$network.add_Hovered({
        param($l, $i, $f)
        $network.Tip = if ($l -lt 0) { $null } elseif ($f -ge 0) { Get-WeightNote $l $i $f } else { Get-NeuronNote $l $i }
        $network.Invalidate()
    })
$weightList.add_WeightSelected({ param($i) if ($i -ge 0) { if ($app.Shown) { $i = $app.Shown[$i] }; Set-Note 'This weight' (Get-WeightNote $network.SelectedLayer $network.SelectedIndex $i) } })
$weightList.add_WeightChanged({
        param($i, $value)
        if ($app.Shown) { $i = $app.Shown[$i] }
        $before = Get-EditStart
        $app.Net.SetWeight($network.SelectedLayer - 1, $network.SelectedIndex, $i, $value)
        $app.Classic = $null
        Update-Sample
        Update-LessonView -Full
        Update-Stats
        if (-not $app.Course -or (Get-CourseStep).Curve) { Update-Curve }
        Set-Note 'This weight' (Get-WeightNote $network.SelectedLayer $network.SelectedIndex $i)
        Show-EditChange Weight $before
    })
$view.Map.add_DotAdded({
        param($x, $y, $class)
        $app.Dots.Add([float[]]($x, $y, $class))
        $app.Data = New-PSNeuronDataset -Rows $app.Dots.ToArray() -InputCount 2
        $app.Order = $null
        $app.Change = $null
        if (-not $app.Moved) { $app.Moved = 'Dots' }
        Update-LessonView
        Update-Stats
        Update-Coach -Now
    })
$view.Words.add_WordPicked({ param($word) $app.Writing = 0; Add-Word $word })
foreach ($v in $view.Words, $view.Fault) {
    $v.Box.add_TextChanged({
            # Not while a lesson is opening, because its network isn't there yet.
            if ($app.Loading -or $this.Parent -ne $view[$app.Lesson.View]) { return }
            Stop-Walk
            Update-Sample
            Update-LessonView -Full
            Update-Weights
            if (-not $app.Course -or (Get-CourseStep).Curve) { Update-Curve }
        })
}
$view.Digits.add_Drawn({
        Update-Sample
        $view.Digits.ShowAnswer($app.Values[-1])
        if (-not $app.Course -or (Get-CourseStep).Curve) { Update-Curve }
    })

$timer = [Windows.Forms.Timer]@{ Interval = 33 }
$timer.add_Tick({ Invoke-Frame })
$walkTimer = [Windows.Forms.Timer]@{ Interval = 1700 }
$walkTimer.add_Tick({ Step-Walk })

$form.add_KeyDown({
        $focus = $form.ActiveControl
        while ($focus -is [Windows.Forms.ContainerControl]) { $focus = $focus.ActiveControl }
        if ($weightList.IsBusy -or $focus -is [Windows.Forms.TextBoxBase]) { return }
        switch ($_.KeyCode) {
            'Space' { Invoke-Step }
            'Escape' { Stop-Walk; Stop-Training }
            'R' { Reset-Network; Set-Note 'Fresh start' 'New random weights. The network knows nothing again.' }
            default { return }
        }
        $_.Handled = $true
        $_.SuppressKeyPress = $true
    })
$form.add_Resize({ Set-Layout })
$form.add_FormClosing({ $timer.Stop(); $walkTimer.Stop() })

Open-Lesson ($Lesson ? $Lesson : 'Neuron')
if ($SmokeTest) {
    . (Join-Path $PSScriptRoot '..' 'tests' 'Test-Window.ps1')
    exit $script:windowFailures
}
Read-Progress
if (-not $Lesson) {
    if ($app.Bookmark) { Resume-Course } elseif (-not $app.Finished) { Start-Course }
}
$form.add_Shown({ $form.Activate() })
if ($CarCourse) { $form.add_Shown({ Show-CarCourse }) }
$timer.Start()
# Otherwise the dialog would belong to the splash window and close along with it.
if ($Splash) { $Splash.Dispose() }
try { $null = $form.ShowDialog() }
finally { foreach ($d in $timer, $walkTimer, $tips, $menu, $courseMenu, $form) { $d.Dispose() } }
