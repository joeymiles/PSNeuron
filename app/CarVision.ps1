# The second course: how a car learns to see. It follows the order of a public talk by Andrej Karpathy
# (Tesla AI Day, 2021): start with the simplest version, find out where it breaks, add one idea.
# All words, pictures and networks here are our own, small, and run on this computer.

$talkUrl = 'https://www.youtube.com/watch?v=3SypMvnQT_s'
$car = $null

# ---- the networks ----------------------------------------------------------
# Make prepares one. Train works on it for a moment and returns how far it is, 0 to 1. Score measures it when done.

function New-HeadTraining([int[]]$Questions) {
    @{ Net = [PSNeuron.FastNetwork]::new([int[]]@(([PSNeuron.Highway]::Wide * [PSNeuron.Highway]::High), 12, $Questions.Count), 'tanh', 'Sigmoid', 0.05, 1)
        Data = [PSNeuron.Highway]::Make(3000, 1, $Questions); Questions = $Questions; Epochs = 12
    }
}
function Get-HeadScore($Model) {
    # How often each answer is right on 1,000 pictures it has never seen.
    $test = [PSNeuron.Highway]::Make(1000, 99, $Model.Questions)
    $right = [double[]]::new($Model.Questions.Count)
    foreach ($i in 0..999) {
        $said = $Model.Net.Predict($test.Inputs[$i])
        for ($q = 0; $q -lt $right.Count; $q++) { if ([PSNeuron.Highway]::Right($Model.Questions[$q], $said[$q], $test.Targets[$i][$q])) { $right[$q] += 0.001 } }
    }
    , $right
}
function New-RoadTraining([int]$Frames) {
    @{ Net = [PSNeuron.FastNetwork]::new([int[]]@(($Frames * [PSNeuron.Crossing]::Seen), 48, [PSNeuron.Crossing]::Spots), 'tanh', 'Softmax', 0.01, 1)
        Data = [PSNeuron.Crossing]::Make(10000, $Frames, 1); Frames = $Frames; Epochs = 20
    }
}
$trainEpochs = {
    param($m)
    $null = $m.Net.TrainFor($m.Data, $m.Epochs - $m.Net.Epoch, 40)
    $m.Net.Epoch / $m.Epochs
}
$carModels = @{
    Lane     = @{ Make = { New-HeadTraining 0 }; Train = $trainEpochs; Score = { param($m) Get-HeadScore $m } }
    Others   = @{ Make = { $m = New-HeadTraining 1; $m.Second = New-HeadTraining 2; $m }
        Train = { param($m) if ($m.Net.Epoch -lt $m.Epochs) { 0.5 * (& $trainEpochs $m) } else { 0.5 + 0.5 * (& $trainEpochs $m.Second) } }
        Score = { param($m) , [double[]]@((Get-HeadScore $m)[0], (Get-HeadScore $m.Second)[0]) }
    }
    Shared   = @{ Make = { New-HeadTraining 0, 1, 2 }; Train = $trainEpochs; Score = { param($m) Get-HeadScore $m } }
    Separate = @{ Make = { $s = [PSNeuron.SeparateCameras]::new(1); $s.MakeData(12000, 1); @{ Net = $s.Network; Data = $s.Data; Cameras = $s; Epochs = 30 } }
        Train = $trainEpochs
        Score = { param($m) @(foreach ($join in 0, 3, 7) { , $m.Cameras.Score($join, 500, 5) }) }
    }
    Map      = @{ Make = { @{ Net = [PSNeuron.AttentionMap]::new(1); Data = [PSNeuron.MapLesson]::Make(4000, 1, 0, $false); Test = [PSNeuron.MapLesson]::Make(200, 5, 0, $false); Epochs = 16 } }
        Train = { param($m) $m.Net.TrainFor($m.Data, $m.Epochs, 60, 0.02); $m.Net.Progress($m.Epochs) }
        Score = { param($m)
            , [double[]]@(foreach ($c in @(0, $false), @(10, $false), @(10, $true)) { [PSNeuron.MapLesson]::Score($m.Net, [PSNeuron.MapLesson]::Make(500, 7777, $c[0], $c[1])) })
        }
    }
    Glance   = @{ Make = { New-RoadTraining 1 }; Train = $trainEpochs; Score = { param($m) , [PSNeuron.Crossing]::Score($m.Net, $m.Frames, 1500, 99) } }
    Memory   = @{ Make = { New-RoadTraining ([PSNeuron.Crossing]::Frames) }; Train = $trainEpochs; Score = { param($m) , [PSNeuron.Crossing]::Score($m.Net, $m.Frames, 1500, 99) } }
}

function Test-CarReady([string]$Name) { [bool]($car.Models[$Name] -and $car.Models[$Name].Scores) }
function Format-Percent([double]$Share) { "$([math]::Round(100 * $Share))%" }

# ---- the stages ------------------------------------------------------------
# Parts: the system so far, + marks what is new. Needs: networks the step trains. Look: which screen to show.

$carStages = @(
    @{ Tab = '1  One camera'; Parts = 'One camera', 'A small network', 'One answer'; Steps = @(
            @{ Title = 'Start with one camera and one question'; Look = 'Front'; Needs = @('Lane')
                Text  = 'A car that drives itself has to turn pictures into facts. The simplest start is one camera, one picture at a time, and one question: how far are we from the middle of the lane? That is enough to stay in a lane on a quiet highway, and it is close to where the talk says they began.'
                Why   = 'A picture is only a grid of brightness numbers. This one has 280. The network gets all of them and learns which ones matter for the lane.'
                Task  = 'Press Train and watch its answer meet the truth.'
                After = { "It gets the lane right in $(Format-Percent $car.Models.Lane.Scores[0]) of 1,000 pictures it has never seen. Press New picture to try others." }
            }
            @{ Title = 'The wall: every new question costs a whole network'; Look = 'Front'; Needs = @('Lane', 'Others')
                Text  = 'Now ask two more things: is there a car right ahead, and is the light red? The lane network can''t say. The obvious fix is one more network for each question. It works, but look at the cost on the right: each network starts from the raw picture and finds the same edges and shapes all over again.'
                Why   = 'A real car asks many questions many times a second, on a computer that has to fit in the car. Paying the full price for each one runs out of time.'
                Task  = 'Press Train to add the two extra networks.'
                After = 'Three questions, three networks, three times the work.'
            }
        )
    }
    @{ Tab = '2  Shared backbone'; Parts = 'One camera', '+Shared backbone', '+Three heads'; Steps = @(
            @{ Title = 'The fix: look once, answer many times'; Look = 'Shared'; Needs = @('Lane', 'Others', 'Shared')
                Text  = 'Keep the first part of the network, which turns pixels into useful features, and let every question use it. That part is called the backbone. Each question then gets its own small head on top. The talk calls this a HydraNet, after the monster with one body and many heads.'
                Why   = 'What helps to find a lane line, such as edges and bright spots, also helps to find a car. So the expensive part only has to be done once.'
                Task  = 'Press Train to teach one network all three.'
                After = { "The same three answers for $(Format-Percent ($car.SharedWork / $car.SeparateWork)) of the work. Each extra question now adds only 12 multiplications." }
            }
            @{ Title = 'In the talk: a much deeper backbone'; Look = 'Shared'; Needs = @('Lane', 'Others', 'Shared')
                Text  = 'Our backbone is a single layer. Tesla''s was a deep one called a RegNet. It described the picture at several sizes: fine detail for small things, a coarse view for the whole scene. A part called a BiFPN let the sizes talk to each other, so a few vague pixels far away can be read as a car because the big picture says that a road ends there.'
                Why   = 'Sharing has two more benefits they mention. Teams can improve one head without disturbing the others, and the features can be saved, so the heads can be trained again without redoing the slow part.'
            }
        )
    }
    @{ Tab = '3  Camera by camera'; Parts = '+Eight cameras', '+A network for each view', '+Hand-written merging'; Steps = @(
            @{ Title = 'One camera is not enough, so use eight'; Look = 'World'; Scene = 'Any'
                Text  = 'To pull out into traffic you have to see all around. From here on we look at a tiny flat world from above. Our car is the white one in the middle. Eight cameras look out in a circle. To keep it small, each camera sees one row of eight pixels, and brighter means taller or closer. The strip below the map shows all 64 pixels.'
                Why   = 'What the car needs is the map: where things are, in meters. What it gets is the strip. Everything from here on is about getting from the strip to the map.'
            }
            @{ Title = 'The obvious way: ask each camera, then combine'; Look = 'Separate'; Needs = @('Separate'); Scene = 'Split'
                Text  = 'Let one network look at each camera view and report the vehicle it sees and where. Then rules written by hand put all reports on one map. It is the natural next step, and in the talk something like it was good enough for simple jobs.'
                Why   = 'We picked a scene that goes wrong. A truck this close spans several cameras. Each sees only a piece, has to guess the distance from it, and reports a vehicle of its own.'
                Task  = 'Press Train to teach the camera network.'
                After = { "The dashed boxes are the reports: $($car.Reported) for $($car.Really) real $(if ($car.Really -eq 1) { 'vehicle' } else { 'vehicles' })." }
            }
            @{ Title = 'The wall: no merging rule is right'; Look = 'Merging'; Needs = @('Separate'); Scene = 'Split'
                Text  = 'Try to repair it by hand: when two reports are close together, call them one vehicle. Use the buttons to change how close. A small distance leaves doubles. A large one swallows real cars that stand next to each other. The count can come out about right on average while the map stays just as wrong.'
                Why   = 'The rules only see the reports. Whatever a camera left out, such as "this may be part of something longer", is gone before the merging starts. In the talk, code like this also needed endless tuning.'
            }
        )
    }
    @{ Tab = '4  One map'; Parts = 'Eight cameras', '+Straighten', 'Shared backbone', '+Attention', '+Map'; Steps = @(
            @{ Title = 'The fix: let one network draw the map itself'; Look = 'Map'; Needs = @('Separate', 'Map'); Scene = 'Any'
                Text  = 'Give all the cameras to one network and train it on the answer we really want: the map. Nobody writes a merging rule. The talk calls this map "vector space". Training takes about 20 seconds on most computers, because here every square of the map has to learn where to look.'
                Why   = 'The map score is 100% when every square is right. It counts both missed squares and invented ones. Red squares are where the network thinks something is, and the outlines show what is really there.'
                Task  = 'Press Train and watch the red squares find the vehicles.'
                After = { "The map score is $(Format-Percent $car.Models.Map.Scores[0]), against $(Format-Percent $car.BestSeparate) for the best hand-written rule." }
            }
            @{ Title = 'Attention: where does this square look?'; Look = 'Attention'; Needs = @('Separate', 'Map'); Scene = 'Any'
                Text  = 'Each square of the map asks a question, roughly "what is over here?". Each camera pixel has a label for what it can tell about. Where question and label match, the square looks hard; elsewhere it hardly looks. That is attention, the idea at the heart of a transformer, the kind of network behind today''s chatbots.'
                Why   = 'Nobody told the squares which camera faces which way. They worked it out from examples. In our toy, a square always looks in the same places. In Tesla''s network, what is in the picture also changes where it looks.'
                Task  = 'Click a square on the middle map. Blue shows where it looks.'; Done = { $car.Clicked }; Show = { Select-Square 24 }
                After = 'It looks mostly towards itself, across camera borders if it has to. Try the corners, and squares near the car.'
            }
            @{ Title = 'A smaller wall: no two cars are built the same'; Look = 'Turned'; Needs = @('Separate', 'Map'); Scene = 'Any'
                Text  = 'The squares learned where to look for perfectly mounted cameras. In a real car, each camera sits a little differently. Here they are turned by 10 degrees. Everything lands beside its place, and the score drops. The fix is simple geometry: before the network sees it, shift each picture to what a perfectly placed camera would have seen.'
                Why   = 'The network can''t know that the cameras are turned, but we can measure it. If you know a rule exactly, use it, and leave the network the part nobody can write down.'
                Task  = 'Press Straighten the pictures.'; Done = { $car.Straight }; Show = { Set-Straight $true }
                After = { "From $(Format-Percent $car.Models.Map.Scores[1]) back to $(Format-Percent $car.Models.Map.Scores[2]). In the talk, this step is called rectifying to a virtual camera." }
            }
        )
    }
    @{ Tab = '5  Memory'; Parts = 'Eight cameras', 'Straighten', 'Shared backbone', 'Attention', '+Memory', 'Map'; Steps = @(
            @{ Title = 'The wall: out of sight, out of mind'; Look = 'Glance'; Needs = @('Glance'); Drive = $true
                Text  = 'So far, every picture is a fresh start. Watch the car pass behind the parked truck. For a moment no camera can see it. A person knows that it is still there. A network that only gets the present moment can''t know, so it can only guess. It can''t tell a moving car from a parked one either.'
                Why   = 'This is not a weak network. The answer simply isn''t in the picture. When the information is missing from the input, more training can''t help.'
                Task  = 'Press Train. This network says where on the far road the car is.'
                After = { "It is within 2 meters $(Format-Percent $car.Models.Glance.Scores[0]) of the time while the car is in view, and $(Format-Percent $car.Models.Glance.Scores[1]) while it is hidden. Watch the red smear behind the truck." }
            }
            @{ Title = 'The fix: remember the last few moments'; Look = 'Memory'; Needs = @('Glance', 'Memory'); Drive = $true
                Text  = 'Keep the last eight moments in a queue, about three seconds, and give the network all of them. Now it can see on which side the car went in, and how fast. So it can work out where it must be, even with nothing to see.'
                Why   = 'We changed what the network gets, not how big its hidden layer is. That is often the better fix: first ask whether the input contains the answer.'
                Task  = 'Press Train, then compare the two maps.'
                After = { "Hidden cars are now found $(Format-Percent $car.Models.Memory.Scores[1]) of the time, up from $(Format-Percent $car.Models.Glance.Scores[1])." }
            }
            @{ Title = 'In the talk: two kinds of queue, and a map that remembers'; Look = 'Memory'; Needs = @('Glance', 'Memory'); Drive = $true
                Text  = 'Tesla''s queue stored features instead of pictures, and it filled in two ways. One added a moment many times a second, which helps with hidden cars. The other added one each time the car had moved a certain distance, so that lane arrows passed long ago were still there after a wait at a red light. A spatial RNN then kept a map as it drove and updated only the part it could see.'
                Why   = 'Ours is the simplest version: a fixed queue by time. Wait at a light for ten seconds, and it forgets everything from before. That is the reason for the second queue.'
            }
        )
    }
    @{ Tab = '6  All together'; Parts = 'Eight cameras', 'Straighten', 'Shared backbone', 'Attention', 'Memory', 'Heads'; Steps = @(
            @{ Title = 'The first idea and the last, side by side'; Look = 'Together'; Needs = @('Separate', 'Map', 'Memory'); Drive = $true
                Text  = 'The same cameras, the same moment. In the middle, each camera reports on its own and rules combine the reports. On the right, one map is drawn from all cameras, and memory keeps track of the car on the far road. Watch what happens as it passes behind the truck.'
                Why   = 'The squares near us come from the attention network, and the far road from the memory network. We trained those two apart to keep it quick. In Tesla''s system it is one network, so every part learns to help the final answer.'
                Task  = 'This needs the networks from earlier stages. Press Train.'
                After = 'Each part is here because the version before it broke in a way you have now seen.'
            }
            @{ Title = 'Now you can follow the talk'; Look = 'Recap'; Needs = @()
                Text  = 'Read the pipeline above from left to right. Eight pictures are straightened to a virtual camera. A shared backbone turns them into features. Attention moves the features onto one map seen from above. Memory adds what was seen before. Heads read off cars, lanes and lights. That one sentence each is the architecture in the talk.'
                Why   = 'Behind all this is one habit: build the simplest version, find out exactly where it breaks, and add only what fixes that. Later parts of the event cover how the car plans its path, and how all the examples get their labels.'
            }
        )
    }
)

# ---- what is on the screen -------------------------------------------------

function ConvertTo-Box($Vehicles) { , [float[][]]@(foreach ($v in $Vehicles) { , [float[]]($v.X, $v.Y, $v.HalfX, $v.HalfY, [int]$v.Truck) }) }

function New-CarScene([string]$Kind) {
    for ($try = 0; $try -lt 300; $try++) {
        $scene = [PSNeuron.Road]::Scene($car.Random, 3, 0)
        if ($Kind -ne 'Split' -or -not (Test-CarReady Separate)) { break }
        if ($scene.Count -eq 1 -and $car.Models.Separate.Cameras.Detect([PSNeuron.Road]::See($scene, 0), 0).Count -ge 3) { break }
    }
    $car.Scene = $scene
    $car.Turned = $car.Random.Next(2) * 20 - 10
    if ($car.Middle.Chosen -lt 0) { $car.Middle.Look = $null }
}

function New-CarPicture {
    $car.View = [PSNeuron.Highway]::Random($car.Random)
    $car.Picture = [PSNeuron.Highway]::Picture($car.View, $car.Random)
}

function Show-Front {
    $f = $car.Front; $truth = [PSNeuron.Highway]::Answers($car.View)
    $f.Picture = $car.Picture
    $said = [double[]](-1, -1, -1)
    if ($car.Step.Look -eq 'Shared') { if ($car.Models.Shared) { $said = $car.Models.Shared.Net.Predict($car.Picture) } }
    else {
        if ($car.Models.Lane) { $said[0] = $car.Models.Lane.Net.Predict($car.Picture)[0] }
        if ($car.Models.Others) { $said[1] = $car.Models.Others.Net.Predict($car.Picture)[0]; $said[2] = $car.Models.Others.Second.Net.Predict($car.Picture)[0] }
    }
    $names = 'Off the middle', 'A car ahead?', 'A red light?'
    # The lane is about 3.6 meters wide, and the pictures drift up to 1 meter either way.
    $asWords = { param($q, $v) if ($q -eq 0) { $m = 2 * $v - 1; "$('{0:0.0}' -f [math]::Abs($m)) m $(if ($m -lt 0) { 'left' } else { 'right' })" } elseif ($v -ge 0.5) { 'yes' } else { 'no' } }
    $f.Lines = [string[][]]@(foreach ($q in 0..2) {
            $known = $said[$q] -ge 0
            , [string[]]@($names[$q], $(if ($known) { & $asWords $q $said[$q] } else { 'can''t say' }), (& $asWords $q $truth[$q]), $(if (-not $known) { '' } elseif ([PSNeuron.Highway]::Right($q, $said[$q], $truth[$q])) { 'yes' } else { 'no' }))
        })
    $f.Invalidate()
}

function Set-Bars($Bars, [string]$Title, [object[]]$Rows, [string]$Note) {
    # Each row is label, share, text, color. A share of -1 shows that there is no number yet.
    $Bars.Title = $Title; $Bars.Note = $Note
    $Bars.SetBars([string[]]@($Rows | ForEach-Object { $_[0] }), [double[]]@($Rows | ForEach-Object { $_[1] }), [string[]]@($Rows | ForEach-Object { $_[2] }), [int[]]@($Rows | ForEach-Object { $_[3] }))
}

function Get-MapRows([string]$Look) {
    $rows = @()
    if ($Look -ne 'Merging') {
        $s = $car.BestSeparate
        $rows += , @('Camera by camera', $s, (Format-Percent $s), 1)
        $m = $car.Models.Map
        $now = if (Test-CarReady Map) { $m.Scores[0] } elseif ($m) { $m.Now } else { -1 }
        $rows += , @('One network for the map', $now, (Format-Percent $now), 2)
        if ($Look -eq 'Turned') {
            $ready = Test-CarReady Map
            $rows += , @('The same, cameras turned', $(if ($ready) { $m.Scores[1] } else { -1 }), $(if ($ready) { Format-Percent $m.Scores[1] }), 1)
            $rows += , @('Turned, then straightened', $(if ($ready -and $car.Straight) { $m.Scores[2] } else { -1 }), $(if ($ready) { Format-Percent $m.Scores[2] }), 2)
        }
    }
    , $rows
}

function Show-CarViews {
    # Draws the current step. The road views follow the scene, or the crossing while something drives.
    $look = $car.Step.Look
    $front = $look -in 'Front', 'Shared'
    $car.Front.Visible = $front
    $car.Left.Visible = -not $front
    $car.Middle.Visible = -not $front -and $look -ne 'Recap'
    $car.Facts.Visible = $front -or $look -eq 'Recap'
    $car.Right.Visible = $look -eq 'Together'
    $car.Bars.Visible = $look -ne 'Together'
    if ($front) { Show-Front; Show-HeadBars; return }
    if ($look -eq 'Recap') { $car.Left.Wipe(); Show-Recap; return }

    foreach ($v in $car.Left, $car.Right) { $v.Wipe() }
    $keep = $car.Middle.Chosen
    $car.Middle.Wipe()
    $car.Left.Title = 'What is really there'
    if ($car.Step.Drive) { Show-Crossing } else { Show-Still $keep }
    foreach ($v in $car.Left, $car.Middle, $car.Right) { $v.Invalidate() }
}

function Show-Still([int]$Chosen) {
    $look = $car.Step.Look
    $turned = if ($look -eq 'Turned') { $car.Turned } else { 0 }
    $row = [PSNeuron.Road]::See($car.Scene, $turned)
    $boxes = ConvertTo-Box $car.Scene
    $car.Left.Vehicles = $boxes; $car.Left.Row = $row
    $car.Left.Legend = if ($turned) { 'The strip shows what the turned cameras see.' } else { 'The strip is what the cameras see: brighter is taller or closer.' }
    $m = $car.Middle
    $m.Vehicles = $boxes; $m.OutlineOnly = $true; $m.Row = $row
    if ($look -eq 'World') {
        $m.Title = 'What the car should work out'; $m.Squares = [PSNeuron.Road]::Map($car.Scene)
        $m.Legend = 'The same scene as squares of about 3 meters: red where something stands.'
        Set-Bars $car.Bars 'Three things that make it hard' @() "Distance. The strip doesn't say how far away something is. A tall truck far off and a low car nearby can look the same.`n`nBorders. A long truck beside us can fill three cameras, and none of them sees all of it.`n`nHiding. Whatever stands behind something else isn't in any picture.`n`nPress New scene a few times and try to guess the map from the strip."
    }
    elseif ($look -in 'Separate', 'Merging') {
        $m.Title = 'What the cameras report'
        $join = if ($look -eq 'Merging') { $car.Join } else { 0 }
        if ($car.Models.Separate) {
            $found = $car.Models.Separate.Cameras.Detect($row, $join)
            $m.Reports = ConvertTo-Box $found
            $car.Reported = $found.Count; $car.Really = $car.Scene.Count
        }
        $m.Legend = "Dashed: reported vehicles$(if ($join) { ", merged within $join meters" }). Outlines: what is really there."
        Show-SeparateBars
    }
    else {
        $m.Title = 'What the network thinks'
        if ($turned -and $car.Straight) { $row = [PSNeuron.Road]::Straighten($row, $turned); $m.Row = $row }
        if ($car.Models.Map) { $m.Squares = $car.Models.Map.Net.Predict($row) }
        $m.Legend = 'Red: how sure the network is that something is there.'
        if ($look -eq 'Attention') {
            $m.CanChoose = $true; $m.Cursor = 'Hand'; $m.Chosen = $Chosen
            if ($Chosen -ge 0 -and $car.Models.Map) { $m.Look = $car.Models.Map.Net.LookOf($Chosen); $m.Legend = 'Blue: the directions and pixels this square looks at.' }
        }
        $note = switch ($look) {
            'Turned' { 'Same network, same weights. Only the pictures changed.' }
            'Attention' { "The deeper the blue, the more that pixel counts for the square.`n`nMost squares look in a narrow beam. Those right beside the car take in much more." }
            default { "Measured on 500 scenes it has never seen.`n`nIt still makes mistakes. A distant or half-hidden car is hard to place with so few pixels, and this network is tiny." }
        }
        Set-Bars $car.Bars 'Map score' (Get-MapRows $look) $note
    }
}

function Show-SeparateBars {
    $ready = Test-CarReady Separate
    $rows = @(); $kinds = @('No merging', 0), @('Merge within 3 m', 3), @('Merge within 7 m', 7)
    for ($i = 0; $i -lt 3; $i++) {
        if ($car.Step.Look -eq 'Separate' -and $i) { break }
        $s = if ($ready) { $car.Models.Separate.Scores[$i] }
        $rows += , @("$($kinds[$i][0]): map score", $(if ($ready) { $s[0] } else { -1 }), $(if ($ready) { Format-Percent $s[0] }), $(if ($car.Step.Look -eq 'Merging' -and $car.Join -eq $kinds[$i][1]) { 1 } else { 0 }))
    }
    $note = if (-not $ready) { 'The map score is 100% when every square of the map is right, counting missed and invented ones.' }
    else {
        $all = $car.Models.Separate.Scores
        if ($car.Step.Look -eq 'Separate') { "Over 500 scenes, the cameras report $('{0:0.0}' -f $all[0][1]) vehicles for every $('{0:0.0}' -f $all[0][2]) that are there.`n`nThe map score is 100% when every square of the map is right, counting missed and invented ones." }
        else { "Vehicles reported per scene:`n$('{0:0.0}' -f $all[0][1]) without merging, $('{0:0.0}' -f $all[1][1]) within 3 m, $('{0:0.0}' -f $all[2][1]) within 7 m. Really there: $('{0:0.0}' -f $all[0][2]).`n`nMerging fixes the count, but not the map." }
    }
    Set-Bars $car.Bars 'How good is the map?' $rows $note
}

function Show-HeadBars {
    $names = 'Lane', 'Car ahead', 'Red light'
    $shared = $car.Step.Look -eq 'Shared'
    $scores = [double[]](-1, -1, -1)
    if ($shared) { if (Test-CarReady Shared) { $scores = $car.Models.Shared.Scores } }
    else {
        if (Test-CarReady Lane) { $scores[0] = $car.Models.Lane.Scores[0] }
        if (Test-CarReady Others) { $scores[1] = $car.Models.Others.Scores[0]; $scores[2] = $car.Models.Others.Scores[1] }
    }
    Set-Bars $car.Facts $(if ($shared) { 'One network, three heads' } else { 'How often it is right' }) @(foreach ($i in 0..2) { , @($names[$i], $scores[$i], (Format-Percent $scores[$i]), 2) }) "Measured on 1,000 pictures it has never seen.`n`nThese drawn pictures are far easier than a real road, so nearly every answer is right. The point here is the cost."
    $one = $car.SeparateWork / 3
    $rows = @(if ($shared) {
        @(, @('Three separate networks', 1, ('{0:N0}' -f $car.SeparateWork), 1)) + @(, @('One backbone, three heads', $(if (Test-CarReady Shared) { $car.SharedWork / $car.SeparateWork } else { -1 }), ('{0:N0}' -f $car.SharedWork), 2))
    }
    else {
        $count = [int](Test-CarReady Lane) + 2 * [int](Test-CarReady Others)
        , @("$(if ($count) { $count } else { 'No' }) network$(if ($count -ne 1) { 's' })", $(if ($count) { $count / 3 } else { -1 }), ('{0:N0}' -f ($one * $count)), 1)
    })
    Set-Bars $car.Bars 'Work for each picture' $rows "Counted in multiplications, one for each weight. That is most of the work a network does.`n`nTesla's cameras delivered 1280 by 960 pixels, 36 times a second. At that size, doing the same work three times really hurts."
}

function Show-Crossing {
    $c = $car.Crossing; $ago = $car.Ago; $look = $car.Step.Look
    $now = $c.At($ago); $boxes = ConvertTo-Box $now
    $row = [PSNeuron.Road]::See($now, 0)
    $hidden = $c.Hidden($ago)
    $car.Left.Vehicles = $boxes; $car.Left.Row = $row
    $car.Left.Legend = if ($now.Count -lt 2) { 'The car is out of range.' } elseif ($hidden) { 'Right now, no camera can see the car.' } else { 'The car on the far road is in view.' }
    $spots = { param($name) if ($car.Models[$name]) { , $car.Models[$name].Net.Predict($c.Queue($car.Models[$name].Frames, $ago)) } }
    foreach ($v in $car.Middle, $car.Right) { $v.Vehicles = $boxes; $v.OutlineOnly = $true; $v.Row = $row }
    if ($look -eq 'Together') {
        $car.Middle.Title = 'Camera by camera'
        if ($car.Models.Separate) { $car.Middle.Reports = ConvertTo-Box $car.Models.Separate.Cameras.Detect($row, 3) }
        $car.Middle.Legend = 'Dashed: reported vehicles, merged within 3 meters.'
        $car.Right.Title = 'One map with memory'
        if ($car.Models.Map) {
            # The far road belongs to the memory network, so its rows are left to it.
            $squares = $car.Models.Map.Net.Predict($row)
            for ($i = 0; $i -lt 20; $i++) { $squares[$i] = 0 }
            $car.Right.Squares = $squares
        }
        $car.Right.Spots = & $spots Memory
        $car.Right.Legend = 'Red: how sure the networks are. Outlines: what is really there.'
        return
    }
    $which = if ($look -eq 'Glance' -or -not $car.Models.Memory) { 'Glance' } else { 'Memory' }
    $car.Middle.Title = if ($which -eq 'Glance') { 'Only the present moment' } else { 'With the last eight moments' }
    $car.Middle.Spots = & $spots $which
    $car.Middle.Legend = 'Red: where on the far road it thinks the car is.'
    $rows = foreach ($n in @(, @('Glance', 'Only now', 1)) + @(if ($look -eq 'Memory') { , @('Memory', 'With memory', 2) })) {
        foreach ($k in 0, 1) {
            $ready = Test-CarReady $n[0]
            , @("$($n[1]), car $(('in view', 'hidden')[$k])", $(if ($ready) { $car.Models[$n[0]].Scores[$k] } else { -1 }), $(if ($ready) { Format-Percent $car.Models[$n[0]].Scores[$k] }), $n[2])
        }
    }
    Set-Bars $car.Bars 'Within 2 meters of the truth' $rows $(if ($look -eq 'Glance') { "Measured on 1,500 crossings it has never seen.`n`nWhile the car is hidden, the best it can do is to spread its guess over the truck's shadow." } else { 'Measured on 1,500 crossings neither has seen.' })
}

function Show-Recap {
    $car.Left.Title = 'Our toy world'
    $car.Left.Vehicles = ConvertTo-Box $car.Scene
    $car.Left.Row = [PSNeuron.Road]::See($car.Scene, 0)
    $car.Left.Legend = 'Everything you saw ran on this computer.'
    Set-Bars $car.Facts 'What broke, and what fixed it' @() "One network per question: too much work. Share a backbone.`n`nOne camera: can't see around. Use eight.`n`nMerging reports by hand: doubles and wrong distances. Let one network draw the map, using attention.`n`nCameras mounted differently: the map shifts. Straighten the pictures.`n`nThings pass out of sight: the car forgets them. Add memory."
    Set-Bars $car.Bars 'How far this is from the real thing' @() "Our world is flat, our cameras have eight pixels each, and our networks have a few thousand weights. Tesla's had real video, far larger networks and a very large set of labeled examples. The ideas and their order are the same, the scale is not.`n`nThis course is independent. It was not made or approved by Tesla or by Andrej Karpathy.`n`nIt describes what was shown in August 2021. Their system has changed since then."
    $car.Left.Invalidate()
}

function Select-Square([int]$Cell) {
    $car.Clicked = $true
    $car.Middle.Chosen = $Cell
    Show-CarViews
    Update-CarStep
}
function Set-Straight([bool]$On) { $car.Straight = $On; Show-CarViews; Update-CarStep }

# ---- moving through the course ---------------------------------------------

function Get-CarMissing { @($car.Step.Needs | Where-Object { $_ -and -not (Test-CarReady $_) }) }

function Show-CarStep([int]$Stage, [int]$Step) {
    $car.Stage = $Stage; $car.At = $Step
    $car.Step = $carStages[$Stage].Steps[$Step]
    $car.Queue = @()
    $car.Clicked = $false; $car.Straight = $false; $car.Join = 0
    $car.Middle.Chosen = -1
    for ($i = 0; $i -lt $car.Tabs.Count; $i++) { $car.Tabs[$i].Checked = $i -eq $Stage }
    $car.Pipeline.SetParts([string[]]$carStages[$Stage].Parts)
    if ($car.Step.Scene -and ($car.SceneKind -ne $car.Step.Scene -or $car.Step.Scene -eq 'Split')) { $car.SceneKind = $car.Step.Scene; New-CarScene $car.Step.Scene }
    Show-CarViews
    Update-CarStep
}

function Move-CarStep([int]$By) {
    $stage = $car.Stage; $step = $car.At + $By
    if ($step -ge $carStages[$stage].Steps.Count) { $stage++; $step = 0 }
    elseif ($step -lt 0) { $stage--; $step = $carStages[$stage].Steps.Count - 1 }
    Show-CarStep $stage $step
}

function Update-CarStep {
    # The words and buttons under the pictures.
    $s = $car.Step; $stage = $carStages[$car.Stage]
    $missing = Get-CarMissing
    $training = $car.Queue.Count -gt 0
    $done = -not $missing.Count -and (-not $s.Done -or (& $s.Done))
    $task = if ($training) { "Training: $([int](100 * $car.Progress))%" }
    elseif ($missing.Count) { if ($s.Done) { 'This needs the networks from the steps before. Press Train.' } else { $s.Task ?? 'This needs the networks from the steps before. Press Train.' } }
    elseif ($done) { if ($s.After -is [scriptblock]) { & $s.After } else { $s.After } }
    else { $s.Task }
    $car.Guide.Show("Stage $($car.Stage + 1) of $($carStages.Count), step $($car.At + 1) of $($stage.Steps.Count)", $s.Title, $s.Text, $s.Why, $task, $done, $theme::Amber)
    $last = $car.Stage -eq $carStages.Count - 1 -and $car.At -eq $stage.Steps.Count - 1
    $buttons = @()
    if ($car.Stage -or $car.At) { $buttons += @{ Text = 'Back'; Click = { Move-CarStep -1 } } }
    if ($training) { $buttons += @{ Text = 'Stop'; Click = { Stop-CarTraining } } }
    elseif ($missing.Count) { $buttons += @{ Text = 'Train'; Click = { Start-CarTraining }; Primary = $true } }
    elseif (-not $done) { $buttons += if ($s.Look -eq 'Turned') { @{ Text = 'Straighten the pictures'; Click = { Set-Straight $true }; Primary = $true } } else { @{ Text = 'Do it for me'; Click = { & $car.Step.Show } } } }
    if (-not $last) { $buttons += @{ Text = $(if ($done) { 'Next' } else { 'Skip' }); Click = { Move-CarStep 1 }; Primary = $done } }
    if (-not $training) {
        if ($s.Look -in 'Front', 'Shared') { $buttons += @{ Text = 'New picture'; Click = { New-CarPicture; Show-CarViews } } }
        if ($s.Scene) { $buttons += @{ Text = 'New scene'; Click = { New-CarScene $car.Step.Scene; Show-CarViews; Update-CarStep } } }
        if ($s.Look -eq 'Merging' -and -not $missing.Count) { foreach ($j in @('No merging', 0), @('Within 3 m', 3), @('Within 7 m', 7)) { $buttons += @{ Text = $j[0]; Data = $j[1]; Checked = $j[1] -eq $car.Join; Click = { param($d) $car.Join = $d; Show-CarViews; Update-CarStep } } } }
        if ($s.Look -eq 'Turned' -and $car.Straight) { $buttons += @{ Text = 'Turn them again'; Click = { Set-Straight $false } } }
    }
    if ($last) {
        $buttons += @{ Text = 'Watch the talk'; Click = { Start-Process $talkUrl }; Primary = $true }
    }
    $buttons += @{ Text = 'Back to PSNeuron'; Click = { $car.Window.Close() } }
    Set-CarButtons $buttons
}

function Set-CarButtons([object[]]$Buttons) {
    # Same idea as the main guide: a button that replaces itself is disposed after its click.
    $key = @($Buttons | ForEach-Object { "$($_.Text)|$($_.Primary)" }) -join ';'
    if ($car.Key -eq $key) {
        for ($i = 0; $i -lt $Buttons.Count; $i++) { $car.Buttons[$i].Checked = [bool]$Buttons[$i].Checked }
        return
    }
    $car.Key = $key
    $focused = -not $car.Buttons.Count -or @($car.Buttons | Where-Object Focused).Count
    foreach ($b in $car.Buttons) { $car.Guide.Controls.Remove($b); $app.OldButtons.Add($b) }
    $car.Buttons.Clear()
    $x = Px 18
    foreach ($b in $Buttons) {
        $new = New-Button $b.Text { & $this.Tag.Click $this.Tag.Data } $car.Guide -Primary:([bool]$b.Primary)
        $new.Tag = $b
        $new.Checked = [bool]$b.Checked
        $width = [Windows.Forms.TextRenderer]::MeasureText($b.Text, $(if ($b.Primary) { $theme::Bold } else { $theme::Body })).Width + (Px 20)
        $new.SetBounds($x, $car.Guide.Height - (Px 37), $width, (Px 29))
        $x += $width + (Px 8)
        $car.Buttons.Add($new)
    }
    # Whoever uses the keyboard can keep pressing Enter.
    if ($focused) { $car.Window.ActiveControl = @($car.Buttons | Where-Object Primary)[0] ?? $car.Buttons[0] }
}

# ---- training --------------------------------------------------------------

function Start-CarTraining {
    $car.Queue = @(Get-CarMissing)
    $car.Total = [math]::Max(1, $car.Queue.Count)
    $car.Progress = 0.0
    Update-CarStep
}
function Stop-CarTraining { $car.Queue = @(); Update-CarStep }

function Invoke-CarTraining {
    # One moment of training, so that the window keeps answering.
    $name = $car.Queue[0]
    if (-not $car.Models[$name]) { $car.Models[$name] = & $carModels[$name].Make; return }
    $m = $car.Models[$name]
    $share = & $carModels[$name].Train $m
    $car.Progress = ($car.Total - $car.Queue.Count + $share) / $car.Total
    if ($name -eq 'Map' -and $m.Net.Epoch -ne $m.Seen) { $m.Seen = $m.Net.Epoch; $m.Now = [PSNeuron.MapLesson]::Score($m.Net, $m.Test) }
    if ($share -ge 1) {
        $m.Scores = & $carModels[$name].Score $m
        if ($name -eq 'Separate') { $car.BestSeparate = ($m.Scores | ForEach-Object { $_[0] } | Measure-Object -Maximum).Maximum }
        $m.Data = $null
        if ($m.Second) { $m.Second.Data = $null }
        $car.Queue = @($car.Queue | Select-Object -Skip 1)
        if ($name -eq 'Separate' -and $car.Step.Scene -eq 'Split') { New-CarScene Split }
        Show-CarViews
        Update-CarStep
    }
}

function Invoke-CarFrame {
    $car.Frame++
    foreach ($b in $app.OldButtons) { $b.Dispose() }
    $app.OldButtons.Clear()
    $training = $car.Queue.Count -gt 0
    if ($training) { Invoke-CarTraining }
    if ($car.Step.Drive) {
        $now = $app.Clock.Elapsed.TotalSeconds
        $car.Ago -= [math]::Min(0.2, $now - $car.Last) / [PSNeuron.Road]::FrameSeconds
        $car.Last = $now
        if ($car.Ago -lt 0) { New-CarCrossing }
    }
    # Pictures cost time too, so while it trains they are redrawn less often.
    if ($training -and $car.Queue.Count -and $car.Frame % 5) { return }
    if ($training) { Update-CarStep }
    if ($training -or $car.Step.Drive) { Show-CarViews }
}

function New-CarCrossing {
    # From one side of the map to the other, and "ago" counts down to the end of the drive.
    $c = [PSNeuron.Crossing]::Random($car.Random)
    $c.Speed = [math]::Sign($c.Speed) * 6
    $c.CarX = 13.4 * [math]::Sign($c.Speed)
    $car.Crossing = $c
    $car.Ago = 26.8 / 6 / [PSNeuron.Road]::FrameSeconds
}

# ---- the window ------------------------------------------------------------

function New-CarWindow {
    $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $w = [math]::Min((Px 1180), $area.Width - (Px 20)); $h = [math]::Min((Px 800), $area.Height - (Px 50))
    $window = [Windows.Forms.Form]@{ Text = 'How a car learns to see'; BackColor = $theme::Back; ForeColor = $theme::Text; Font = $theme::Body; ClientSize = [Drawing.Size]::new($w, $h); StartPosition = 'CenterParent'; AutoScaleMode = 'None'; FormBorderStyle = 'FixedDialog'; MinimizeBox = $false; MaximizeBox = $false; ShowInTaskbar = $false; KeyPreview = $true; Icon = $form.Icon }
    $window.add_HandleCreated({ $theme::DarkTitleBar($this) })
    $window.add_KeyDown({ if ($_.KeyCode -eq 'Escape') { $this.Close() } })
    # Closing the window keeps the trained networks and the place, for the next time it opens.
    $kept = $car
    $script:car = @{
        Window = $window; Tabs = @(); Buttons = [Collections.Generic.List[object]]::new(); Key = $null
        Models = @{}; Queue = @(); Total = 1; Progress = 0.0; Frame = 0; Random = [Random]::new(4)
        Stage = 0; At = 0; Step = $null; Scene = $null; SceneKind = $null; Turned = 10; View = $null; Picture = $null
        Join = 0; Clicked = $false; Straight = $false; BestSeparate = -1.0; Reported = 0; Really = 0
        Crossing = $null; Ago = 0.0; Last = $app.Clock.Elapsed.TotalSeconds
        Pipeline = [PSNeuron.Ui.PipelineView]::new(); Guide = [PSNeuron.Ui.GuidePanel]::new()
        Front = [PSNeuron.Ui.FrontView]@{ Wide = [PSNeuron.Highway]::Wide; High = [PSNeuron.Highway]::High; AccessibleName = 'Forward camera' }
        Left = [PSNeuron.Ui.RoadView]@{ AccessibleName = 'What is really there' }; Middle = [PSNeuron.Ui.RoadView]@{ AccessibleName = 'What the network thinks' }; Right = [PSNeuron.Ui.RoadView]@{ AccessibleName = 'One map with memory' }
        Facts = [PSNeuron.Ui.BarsView]::new(); Bars = [PSNeuron.Ui.BarsView]::new()
    }
    # Every weight is one multiplication. Hidden layers have 12 neurons in all of these networks.
    $pixels = [PSNeuron.Highway]::Wide * [PSNeuron.Highway]::High
    $car.SeparateWork = 3 * ($pixels * 12 + 12); $car.SharedWork = $pixels * 12 + 36
    $tab = [int](($w - (Px 24)) / $carStages.Count)
    for ($i = 0; $i -lt $carStages.Count; $i++) {
        $b = New-Button $carStages[$i].Tab { Show-CarStep $this.Tag 0 } $window -Tab
        $b.Tag = $i
        $b.SetBounds((Px 12) + $i * $tab, (Px 6), $tab - (Px 4), (Px 34))
        $car.Tabs += $b
    }
    $guideHeight = Px 214; $top = Px 92; $gap = Px 8
    $car.Pipeline.SetBounds(0, (Px 42), $w, (Px 46))
    $high = $h - $guideHeight - $top - $gap
    $third = [int](($w - 2 * $gap) / 3)
    $car.Front.SetBounds(0, $top, $third, $high); $car.Left.SetBounds(0, $top, $third, $high)
    $car.Middle.SetBounds($third + $gap, $top, $third, $high); $car.Facts.SetBounds($third + $gap, $top, $third, $high)
    $car.Right.SetBounds(2 * ($third + $gap), $top, $w - 2 * ($third + $gap), $high); $car.Bars.SetBounds(2 * ($third + $gap), $top, $w - 2 * ($third + $gap), $high)
    $car.Guide.SetBounds(0, $h - $guideHeight, $w, $guideHeight)
    $car.Guide.ButtonRoom = Px 40
    $window.Controls.AddRange(@($car.Pipeline, $car.Front, $car.Left, $car.Middle, $car.Right, $car.Facts, $car.Bars, $car.Guide))
    $car.Middle.add_SquareClicked({ param($cell) Select-Square $cell })
    if ($kept) { $car.Models = $kept.Models; $car.BestSeparate = $kept.BestSeparate }
    New-CarPicture; New-CarScene Any; New-CarCrossing
    if ($kept) { Show-CarStep $kept.Stage $kept.At } else { Show-CarStep 0 0 }
}

function Show-CarCourse {
    Stop-Training
    Stop-Walk
    New-CarWindow
    # Two timers would take turns for the processor, so the main window rests meanwhile.
    $wasOn = $timer.Enabled
    $timer.Stop()
    $ticker = [Windows.Forms.Timer]@{ Interval = 25 }
    $ticker.add_Tick({ Invoke-CarFrame })
    $ticker.Start()
    if ($form.Visible) { $null = $car.Window.ShowDialog($form) } else { $null = $car.Window.ShowDialog() }
    $ticker.Dispose()
    $car.Window.Dispose()
    if ($wasOn) { $timer.Start() }
}
