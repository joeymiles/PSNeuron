@{
    RootModule        = 'PSNeuron.psm1'
    ModuleVersion     = '2.1.0'
    GUID              = '5d1f3a52-8f0e-4c1b-9a57-7f3a6a0c2b61'
    Author            = 'Joey Miles'
    Copyright         = '(c) Joey Miles. MIT License.'
    Description       = 'Small neural networks you can build, train and look inside from PowerShell.'
    PowerShellVersion = '7.4'
    FunctionsToExport = @(
        'New-PSNeuronNetwork', 'New-PSNeuronDataset', 'Invoke-PSNeuronTraining', 'Get-PSNeuronPrediction',
        'Measure-PSNeuronNetwork', 'Export-PSNeuronNetwork', 'Import-PSNeuronNetwork',
        'ConvertTo-PSNeuronClassic', 'Copy-PSNeuronClassicWeight',
        'Get-PSNeuronAlertData', 'Get-PSNeuronXorData', 'Get-PSNeuronDotData', 'Import-PSNeuronDigit',
        'New-PSNeuronServerReading', 'Get-PSNeuronSurprise', 'New-PSNeuronTextLesson', 'Get-PSNeuronNextWord', 'ConvertTo-PSNeuronWordInput', 'Import-PSNeuronReport', 'Get-PSNeuronCause', 'Get-PSNeuronAdvice',
        'New-PSNeuronRace', 'Get-PSNeuronRaceResult', 'Get-PSNeuronMethodRate',
        'Get-PSNeuronScore', 'New-PSNeuronFaultTest', 'Compare-PSNeuronMethod'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
    PrivateData       = @{ PSData = @{
            Tags       = @('neural-network', 'machine-learning', 'education', 'teaching')
            LicenseUri = 'https://github.com/joeymiles/PSNeuron/blob/main/LICENSE'
            ProjectUri = 'https://github.com/joeymiles/PSNeuron'
        }
    }
}
