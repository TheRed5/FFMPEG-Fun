# Variables you supply
# RUN this immediately after a disc has been ripped in EAC
# $Folder is where you ripped a disc to using EAC

$Folder = "D:\ABWork\"
$TargetSubfolder = "FinalWav\"     # Subfolder inside $Folder

# IMPORTANT - change $DiscPrefix to be the disc number in your collection you just ripped to $Folder
$DiscPrefix = "D06"             # Disc number prefix

$Source = $Folder
$Destination = Join-Path $Folder $TargetSubfolder


Clear-Host;

Get-ChildItem -Path $Source -Filter *.wav |
    Sort-Object Name |
    ForEach-Object -Begin { $i = 1 } -Process {

        $track = "{0:D2}" -f $i;
        $newName = "$DiscPrefix`T$track.wav";
        $destPath = Join-Path $Destination $newName;

        if (-not (Test-Path -LiteralPath $destPath)) 
        {
            Move-Item -LiteralPath $_.FullName -Destination $destPath;
            Write-Host ("Moved and renamed file: " + $destPath) -ForegroundColor Yellow;
        }
        else 
        {
            Write-Host ("Skipping: $newName already exists in destination") -ForegroundColor Red;
        }

        $i++
    }
Write-Host "DONE" -ForegroundColor Green;

Get-Variable -Exclude PWD,*Preference | Remove-Variable -EA 0;
