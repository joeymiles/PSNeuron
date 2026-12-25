<#
.SYNOPSIS
  Opens PSNeuron: watch a small neural network learn, and take it apart while it does.
.DESCRIPTION
  The app runs in a process of its own without a console, so the terminal can be closed.
  Anything that stops it from opening is shown in a message box.
  This file also has to work in Windows PowerShell 5.1, so that it can say what is missing.
.EXAMPLE
  pwsh -File app/Start-PSNeuron.ps1
.EXAMPLE
  pwsh -File app/Start-PSNeuron.ps1 -Lesson Digits
#>
[CmdletBinding()]
param(
    # Opens this lesson. Without it, the course opens where you left it.
    [ValidateSet('', 'Neuron', 'XOR', 'Dots', 'Fault', 'Digits', 'Health', 'Words')] [string]$Lesson,
    # Opens the second course, about how a car learns to see, right away.
    [switch]$CarCourse,
    # Stays in this terminal and shows errors here, for working on the code.
    [switch]$ShowConsole,
    # Opens every lesson, trains it, checks the results and exits. Used by the automated tests.
    [switch]$SmokeTest,
    # Set by this script when it starts the app without a console.
    [switch]$Started
)
$ErrorActionPreference = 'Stop'
$needed = [version]'7.4'
if ([Environment]::OSVersion.Platform -ne 'Win32NT') { throw 'The window needs Windows. The PSNeuron module and the examples folder also work on Linux and macOS.' }

function Show-Problem([string]$Text, [switch]$OfferDownload) {
    if ($SmokeTest -or $ShowConsole) { throw $Text }
    Add-Type -AssemblyName System.Windows.Forms
    if (-not $OfferDownload) { $null = [Windows.Forms.MessageBox]::Show($Text, 'PSNeuron could not start', 'OK', 'Error'); return }
    if ([Windows.Forms.MessageBox]::Show("$Text`n`nOpen the download page now?", 'PSNeuron needs a newer PowerShell', 'YesNo', 'Information') -eq 'Yes') {
        Start-Process 'https://learn.microsoft.com/powershell/scripting/install/installing-powershell-on-windows'
    }
}

function Find-PowerShell {
    # This one if it is new enough, or else a newer one that is installed next to it.
    if ($PSVersionTable.PSVersion -ge $needed) { return (Get-Process -Id $PID).Path }
    $places = @(Get-Command pwsh.exe -All -ErrorAction SilentlyContinue | ForEach-Object { $_.Source }) + "$env:ProgramFiles\PowerShell\7\pwsh.exe"
    foreach ($exe in $places) {
        if (-not (Test-Path -LiteralPath $exe)) { continue }
        try { if ([version]((& $exe -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' | Select-Object -Last 1) -replace '-.*') -ge $needed) { return $exe } } catch { continue }
    }
}

$inside = $Started -or (($SmokeTest -or $ShowConsole) -and $PSVersionTable.PSVersion -ge $needed -and [Threading.Thread]::CurrentThread.GetApartmentState() -eq 'STA')
if (-not $inside) {
    $exe = Find-PowerShell
    if (-not $exe) {
        Show-Problem "PSNeuron needs PowerShell $needed or newer. This computer has $($PSVersionTable.PSVersion)." -OfferDownload
        exit 1
    }
    $line = @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath)
    if ($Lesson) { $line += '-Lesson', $Lesson }
    if ($CarCourse) { $line += '-CarCourse' }
    if ($SmokeTest) { $line += '-SmokeTest' }
    if ($ShowConsole) { $line += '-ShowConsole' }
    if ($SmokeTest -or $ShowConsole) {
        & $exe $line
        exit $LASTEXITCODE
    }
    try {
        # The app gets a console without a window. Closing this terminal doesn't touch it.
        $info = New-Object Diagnostics.ProcessStartInfo $exe
        $info.Arguments = ($line + '-Started' | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }) -join ' '
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $null = [Diagnostics.Process]::Start($info)
        Write-Host 'PSNeuron is opening in a window of its own.'
    }
    catch { Show-Problem "$($_.Exception.Message)"; exit 1 }
    exit 0
}

try {
    $splash = $null
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [Windows.Forms.Application]::EnableVisualStyles()
    $null = [Windows.Forms.Application]::SetHighDpiMode('SystemAware')
    if ($Started) {
        # The first start takes a few seconds, and without a console nothing else would show that.
        $splash = New-Object Windows.Forms.Form -Property @{ FormBorderStyle = 'None'; StartPosition = 'CenterScreen'; BackColor = [Drawing.Color]::FromArgb(22, 24, 28); Size = New-Object Drawing.Size 420, 110; Text = 'PSNeuron' }
        $words = New-Object Windows.Forms.Label -Property @{ Dock = 'Fill'; Text = 'PSNeuron is starting...'; ForeColor = [Drawing.Color]::White; TextAlign = 'MiddleCenter'; Font = New-Object Drawing.Font 'Segoe UI', 13 }
        $splash.Controls.Add($words)
        $splash.Show()
        $splash.Refresh()
    }
    & (Join-Path $PSScriptRoot 'Window.ps1') -Lesson $Lesson -CarCourse:$CarCourse -SmokeTest:$SmokeTest -Splash $splash
    exit $LASTEXITCODE
}
catch {
    if ($splash) { $splash.Dispose() }
    Show-Problem "$($_.Exception.Message)`n`n$($_.InvocationInfo.PositionMessage)"
    exit 1
}
