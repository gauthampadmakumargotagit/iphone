[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

# Fixed test values requested.
$SOURCE_FOLDER = 'This PC\Apple iPhone\Internal Storage'
$DESTINATION_FOLDER = 'D:\Padmakumar\PhotosAndVideos'
$RELATIVE_PATH = '202604__\IMG_0082.MOV'

$sourceDisplayPath = $SOURCE_FOLDER.TrimEnd('\') + '\' + $RELATIVE_PATH
$destinationSubFolder = Split-Path -Path $RELATIVE_PATH -Parent
$destinationFolder = if ([string]::IsNullOrWhiteSpace($destinationSubFolder)) {
    $DESTINATION_FOLDER
} else {
    Join-Path -Path $DESTINATION_FOLDER -ChildPath $destinationSubFolder
}
$destinationName = Split-Path -Path $RELATIVE_PATH -Leaf

New-Item -Path $destinationFolder -ItemType Directory -Force | Out-Null

$psScript = Join-Path $env:TEMP 'PhoneMediaTransferV3_IFileOp.ps1'
if (-not (Test-Path -LiteralPath $psScript -PathType Leaf)) {
    Write-Output "ERROR=Missing generated script: $psScript"
    Write-Output 'TIP=Run the HTA copy action once to generate the temp script.'
    exit 2
}

function Find-ChildFolder {
    param($folder, [string]$name)

    if (-not $folder) { return $null }
    $items = $folder.Items()
    for ($i = 0; $i -lt $items.Count; $i++) {
        $item = $items.Item($i)
        if ($item.IsFolder -and [string]$item.Name -eq $name) {
            return $item.GetFolder
        }
    }
    return $null
}

$sourceParts = $SOURCE_FOLDER -split '\\'
$relativeParts = $RELATIVE_PATH -split '\\'
$shell = New-Object -ComObject Shell.Application
$currentFolder = $shell.Namespace(17)

for ($i = 1; $i -lt $sourceParts.Length; $i++) {
    $currentFolder = Find-ChildFolder -folder $currentFolder -name $sourceParts[$i]
    if (-not $currentFolder) {
        Write-Output ('ERROR=Could not resolve source folder part: ' + $sourceParts[$i])
        Write-Output ('SOURCE_DISPLAY_PATH=' + $sourceDisplayPath)
        exit 3
    }
}

for ($i = 0; $i -lt ($relativeParts.Length - 1); $i++) {
    $currentFolder = Find-ChildFolder -folder $currentFolder -name $relativeParts[$i]
    if (-not $currentFolder) {
        Write-Output ('ERROR=Could not resolve relative folder part: ' + $relativeParts[$i])
        Write-Output ('SOURCE_DISPLAY_PATH=' + $sourceDisplayPath)
        exit 4
    }
}

$sourceItem = $currentFolder.ParseName($destinationName)
if (-not $sourceItem) {
    Write-Output ('ERROR=Could not resolve source file item: ' + $destinationName)
    Write-Output ('SOURCE_DISPLAY_PATH=' + $sourceDisplayPath)
    exit 5
}

$sourcePath = [string]$sourceItem.Path

Write-Output ('SOURCE_DISPLAY_PATH=' + $sourceDisplayPath)
Write-Output ('SOURCE_PATH=' + $sourcePath)
Write-Output ('DESTINATION_FOLDER=' + $destinationFolder)
Write-Output ('DESTINATION_NAME=' + $destinationName)
Write-Output ('SCRIPT=' + $psScript)
Write-Output ('COMMAND=powershell -NoProfile -ExecutionPolicy Bypass -STA -File "' + $psScript + '" -SourcePath "' + $sourcePath + '" -DestinationFolder "' + $destinationFolder + '" -DestinationName "' + $destinationName + '"')

& powershell -NoProfile -ExecutionPolicy Bypass -STA -File $psScript -SourcePath $sourcePath -DestinationFolder $destinationFolder -DestinationName $destinationName
$exitCode = $LASTEXITCODE

Write-Output ('EXIT_CODE=' + $exitCode)
if ((Get-Process -Id (Get-CimInstance Win32_Process -Filter "ProcessId=$PID").ParentProcessId -ErrorAction SilentlyContinue).ProcessName -eq 'explorer') { Read-Host 'Press Enter to close' | Out-Null }
exit $exitCode
