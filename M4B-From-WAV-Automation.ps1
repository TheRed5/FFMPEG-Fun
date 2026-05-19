
# set


$AudioBookTitle = "Haunted, by James Patterson";
$workFolder = "D:\ABWork\FinalWav\";
$trackFile = $workFolder + "Files.txt";
$chapterFile = $workFolder + "Chapters.txt";
$tempM4BFile01 = $workFolder + $AudioBookTitle + "_01.m4b";
$tempM4BFile02 = $workFolder + $AudioBookTitle + "_02.m4b";
$finalM4BFile = "D:\ABWork\ABFinal\" + $AudioBookTitle + ".m4b";
$coverArtFile = $workFolder + $AudioBookTitle + ".jpg";
$chapterLength = 15;  # minutes
$audioBitRate = 128;

$LogPath = ("D:\ABWork\log");

[string]$ds =   ((Get-date).Year).ToString() + `
                ((Get-date).Month).ToString().PadLeft(2,"0") + `
                ((Get-date).Day).ToString().PadLeft(2,"0") + "_" + `
                ((Get-date).Hour).ToString().PadLeft(2,"0") + `
                ((Get-date).Minute).ToString().PadLeft(2,"0") + `
                ((Get-date).Second).ToString().PadLeft(2,"0");
				
				
function Move-ToRecycleBin {
    <#
    .SYNOPSIS
        Moves files or folders to the Recycle Bin instead of permanently deleting them.
    .PARAMETER Path
        One or more file or folder paths to send to the Recycle Bin.
    #>

    param(
        [Parameter(Mandatory=$true, ValueFromPipeline=$true, ValueFromPipelineByPropertyName=$true)]
        [string[]]$Path
    )

    # Load the VisualBasic assembly if not already loaded
    Add-Type -AssemblyName Microsoft.VisualBasic

    foreach ($item in $Path) {
        if (Test-Path $item -PathType Leaf) {
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile(
                $item,
                'OnlyErrorDialogs',
                'SendToRecycleBin'
            )
            Write-Host ("`n`n`n" + "File moved to Recycle Bin: $item" + "`n`n`n") -ForegroundColor Yellow;
        }
        elseif (Test-Path $item -PathType Container) {
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory(
                $item,
                'OnlyErrorDialogs',
                'SendToRecycleBin'
            )
            Write-Host ("`n`n`n" + "Folder moved to Recycle Bin: $item" + "`n`n`n") -ForegroundColor Yellow;
        }
        else {
            Write-Warning "Path not found: $item"
        }
    }
}    	

Clear-Host;

if (!(Test-Path -Path $LogPath))
{
    New-Item -ItemType Directory -path $LogPath | Out-Null;
}

$ErrorActionPreference="SilentlyContinue";
Stop-Transcript | out-null;
$ErrorActionPreference = "Continue";
[string]$logFile = ($LogPath + "\LOG_" + $ds + "_" + $AudioBookTitle + ".txt");
[string]$ffmpegLogFile = ($LogPath + "\LOG_" + $ds + "_" + $AudioBookTitle + "_ffmpeg.txt");  
Start-Transcript -path $logFile -append;

$elapsed = [System.Diagnostics.Stopwatch]::StartNew();

<## -------------------------------------  ##>
#step 1, create the FILES.txt file
# USE EAC (Exact Audio Copy) to create all your individual WAV files from each disc

Write-Host "Step 1, creating list of WAV files to concatonate together" -ForegroundColor Yellow;

Get-ChildItem -Path $workFolder -Filter *.wav |
    Sort-Object Name |
    ForEach-Object { "file '$($_.Name)'" } |
    Set-Content -Path $trackFile;

$msg = ("    Cumulative Elapsed Time: $($elapsed.Elapsed.ToString())");

Write-Host "Step 1, Done" -ForegroundColor Green;
Write-Host $msg -ForegroundColor White;

Start-Sleep -Milliseconds 1500;

<## -------------------------------------  ##>
#step 2, combine all WAV files into one file

Write-Host "Step 2, concatonating list of WAV files into master WAV file" -ForegroundColor Yellow;

#$workItem = "ffmpeg -f concat -safe 0 -i """ + $trackFile + """ -c:a aac -b:a " + $audioBitRate.ToString() + "k -y """ + $workFolder + $AudioBookTitle + "_01.m4b"" 2>&1"; #2>> """ + $ffmpegLogFile + """";
#Write-Host $workItem;
#Invoke-Expression $workItem;

& ffmpeg -loglevel error -f concat -safe 0 -i "$trackFile" `
    -c:a aac `
    -b:a "$audioBitRate`k" `
    -y "$workFolder$AudioBookTitle`_01.m4b" `
    2>> "$ffmpegLogFile" `
    3>$null;


$msg = ("    Cumulative Elapsed Time: $($elapsed.Elapsed.ToString())");

Write-Host "Step 2, DONE" -ForegroundColor Green;
Write-Host $msg -ForegroundColor White;

Start-Sleep -Milliseconds 1500;

#step 3, ffprobe for total time
<## -------------------------------------  ##>

Write-Host "Step 3, getting time duration of master WAV file" -ForegroundColor Green;

$duration = (ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "$tempM4BFile01")
$totalMinutes = $duration / 60;

$msg = ("    Cumulative Elapsed Time: $($elapsed.Elapsed.ToString())");

Write-Host ("Step 3, DONE (Length = " + $totalMinutes.ToString() + " minutes)") -ForegroundColor Green;
Write-Host $msg -ForegroundColor White;

Start-Sleep -Milliseconds 1500;

#step 4, create chapters file
<## -------------------------------------  ##>

Write-Host ("Step 4, creating ad-hoc chapter file with " + $chapterLength.ToString() + " minute increments") -ForegroundColor Green;

$start = 0
$index = 1

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllLines($chapterFile, ";FFMETADATA1", $utf8NoBom)

for ($i = 0; $i -lt $totalMinutes; $i += $chapterLength) {
    $startMs = $i * 60 * 1000
    $endMs = [Math]::Min(($i + $chapterLength) * 60 * 1000, $totalMinutes * 60 * 1000)

    Add-Content $chapterFile ""
    Add-Content $chapterFile "[CHAPTER]"
    Add-Content $chapterFile "TIMEBASE=1/1000"
    Add-Content $chapterFile ("START=" + $startMs.ToString())
    Add-Content $chapterFile ("END=" + $endMs.ToString())
    Add-Content $chapterFile ("title=Chapter " +  $index.ToString())

    $index++
}

$msg = ("    Cumulative Elapsed Time: $($elapsed.Elapsed.ToString())");

Write-Host "Step 4, DONE" -ForegroundColor Green;
Write-Host $msg -ForegroundColor White;

Start-Sleep -Milliseconds 1500;

<## -------------------------------------  ##>
#step 5, embed chapters and coverArt

Write-Host "Step 5, embed chapter markers" -ForegroundColor Yellow;

& ffmpeg -i "$tempM4BFile01" `
    -f ffmetadata -i "$chapterFile" `
    -map_metadata 0 -map_chapters 1 -codec copy `
    -movflags use_metadata_tags `
    -metadata Title="$AudioBookTitle" `
    -metadata Comment="encoded by THOR" `
    -y "$tempM4BFile02" `
    2>> "$ffmpegLogFile" `
    3>$null

$msg = ("    Cumulative Elapsed Time: $($elapsed.Elapsed.ToString())");

Write-Host "Step 5, DONE" -ForegroundColor Green;
Write-Host $msg -ForegroundColor White;

Start-Sleep -Milliseconds 1500;
#Remove-Item -LiteralPath $tempM4BFile01 -Force;
Move-ToRecycleBin $tempM4BFile01;

<## -------------------------------------  ##>
#step 6, embed chapters and coverArt

Write-Host "Step 6, embed cover art" -ForegroundColor Yellow;

& ffmpeg -i "$tempM4BFile02" `
    -i "$coverArtFile" `
    -map 0:a -map 0:t? -map 1:v -c:a copy -c:v copy `
    -disposition:v:0 attached_pic `
    -metadata:s:v title="Cover" `
    -metadata:s:v comment="Cover (front)" `
    -y "$finalM4BFile" `
    2>> "$ffmpegLogFile" `
    3>$null

$msg = ("    Cumulative Elapsed Time: $($elapsed.Elapsed.ToString())");

Write-Host "Step 6, DONE" -ForegroundColor Green;
Write-Host $msg -ForegroundColor White;

Start-Sleep -Milliseconds 1500;
#Remove-Item -LiteralPath $tempM4BFile02 -Force;
Move-ToRecycleBin $tempM4BFile02;
<## -------------------------------------  ##>
#step 7, quality check, chapters

& ffprobe -i "$finalM4BFile" 2>> "$ffmpegLogFile" 3>$null

$msg = ("    Cumulative Elapsed Time: $($elapsed.Elapsed.ToString())");

Write-Host "Step 7, DONE" -ForegroundColor Green;

Write-Host "Process Complete" -ForegroundColor DarkYellow;

Write-Host $msg -ForegroundColor White;

$elapsed.Stop();
Stop-Transcript;

Get-Variable -Exclude PWD,*Preference | Remove-Variable -EA 0;
