[CmdletBinding()]
param(
    $configFile = "C:\Video\work\ffmpeg-currentwork.xlsx",  # OR ffmpeg-currentwork.json
    $parallelJobs = $false,
    $maxJobs = 4
)

Add-Type -AssemblyName Microsoft.VisualBasic;


function Get-FFMPEG_WorkCmd {
    param (
        [string]$MKVFilePath,
        [string]$movieTitle,
        [string]$outputPath,
        [string]$codec,
        [string]$vidBitRate,
        [string]$vidMaxRate,
        [string]$vidBufSize,
        [string]$audBitRate,
        [string]$vidScale,
        [string]$lang,
        [string]$clipStart,
        [string]$clipLength,
        [string]$cropDetect,
        [string]$cloneVid,
        [string]$cloneAud,
        [string]$extension
    )

    [string]$crop = "";
    [string]$myName = [System.Net.Dns]::GetHostName();
    $cropStart = 300;
    $duration = [int](ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "$MKVFilePath")

    if ($duration -lt ($cropStart * 2))
    {
        $cropStart = 30;
    }

    if ( $cropDetect -eq "1" )
    {
        Write-Host "Running FFMPEG -vf CropDetect - for 30 sec of video at the $cropStart second mark : $movieTitle"
        # Run cropdetect on a 60-second slice starting at 5 minutes
        $log = ffmpeg -ss $cropStart -t 30 -i $MKVFilePath -vf "cropdetect" -an -f null - 2>&1

        # Extract the last detected crop string
        $crop = ($log | Select-String -Pattern "crop=\d+:\d+:\d+:\d+" | Select-Object -Last 1).Matches.Value

        Write-Host ("Detected crop: $crop");
    }
    else 
    {
        Write-Host "By passing CropDetect for : $movieTitle";
    }

    # see if we have any DOVI and use a logLevel if we do to prevent screen crap
    $logLevel = "";
    $dovi = ffmpeg -i $MKVFilePath 2>&1 | Select-String "DOVI";

    if ($dovi.Length -gt 0)
    {
        $logLevel = "-loglevel error -stats";
        Write-Host "DOVI detected"
    }

    if (-not (Test-Path -Path $outputPath)) {
        New-Item -ItemType Directory -Path $outputPath | Out-Null
    }

    $outputPath = $outputPath + "\" + $movieTitle + "." + $extension;
    [string]$tl = "";
    [bool]$makeClip = $false;

    if ( ($clipLength -ne "0") -and ($clipLength -ne "") )
    {
        $tl = "-t " + $clipLength;
        $clipStart = "-ss " + $clipStart;
        $makeClip = $true;
    }
    elseif ( ($clipLength -eq "0") -and ($clipStart -ne "0") )
    {
        $tl = "";
        $clipStart = "-ss " + $clipStart;
        $makeClip = $true;
    }
    else 
    {
            $tl = "";
            $clipStart = "";
    }
    # Execute ffprobe to get detailed stream information
    $ffprobeOutput = & ffprobe -v quiet -print_format json -show_format -show_streams "$MKVFilePath"

    # Convert the JSON output to a PowerShell object
    $ffprobeInfo = $ffprobeOutput | ConvertFrom-Json

    [string]$mapString = "";
    [bool]$vidFound = $false;
    [bool]$audFound = $false;
    [bool]$subFound = $false;
    [string]$vidType = "";

    [string]$vidCHUNK = "";
    [string]$audCHUNK = "";


    # Display the detailed stream information
    foreach ($stream in $ffprobeInfo.streams) 
    {

        #Write-Output "Stream Index: $($stream.index)";
        #Write-Output "Codec Type: $($stream.codec_type)";
        #Write-Output "Name: $($stream.codec_name)";
        #Write-Output "Language: $($stream.tags.language)";

        if ( ($stream.codec_type -eq "video") -and ($vidFound -eq $false) ) 
        {
            $vidFound = $true;
            $vidType = $stream.codec_name.ToString();
            $mapString += "-map 0:" + $stream.index.ToString() + " "; 

            $width = [int]$stream.width;

            # when applying our -vf (video filter) the CROP must come first, next a "comma" followed by resizing ($vidScale), all within double quotes
            if ( ([int]$vidScale -lt $width) -and ($cropDetect -eq "1") )
            {
                $stringScale = "-vf ""$crop, scale=" + $vidScale + ":-2:flags=lanczos"" ";
            }
            elseif ( ([int]$vidScale -lt $width) -and ($cropDetect -eq "0") )
            {
                 $stringScale = "-vf ""scale=" + $vidScale + ":-2:flags=lanczos"" ";
            }
            elseif (($cropDetect -eq "1"))
            {
                $stringScale = "-vf ""$crop""";
            }
            else { $stringScale = ""; }
        }
        elseif ( ($stream.codec_type -eq "audio") -and ($audFound -eq $false) ) 
        {
            if ( (($stream.tags.language -eq $lang) -or ($stream.tags.language -eq "und")) -or !($stream.tags.language) ) 
            {
                $audFound = $true;
                $mapString += "-map 0:" + $stream.index.ToString() + " ";
                
            } 
        }
        elseif ( ($stream.codec_type -eq "subtitle") )   #  -and ($subFound -eq $false)
        {
            if ( $stream.tags.language -eq $lang )
            {
                $subFound = $true;
                $mapString += "-map 0:" + $stream.index.ToString() + " "; 
            }
        }
    }

$fullCommand = ""

if ( $cloneVid -eq "1" )
{
    $vidCHUNK = "-c:v copy";
}
elseif ( $codec -eq "libx265" )
{
    $vidCHUNK = "-c:v libx265 -crf 22 -preset slow -x265-params aq-mode=3:psy-rd=2.0:psy-rdoq=1.0 $stringScale"
}
else 
{  #  libx264
    $vidCHUNK = "-c:v h264_nvenc -rc vbr -b:v $vidBitRate -maxrate $vidMaxRate -bufsize $vidBufSize -preset p4 -tune hq -profile:v high -g 48 -rc-lookahead 32 -spatial-aq 1 -temporal-aq 1 -pix_fmt yuv420p $stringScale";
}

if ( $cloneAud -eq "1" )
{
    $audCHUNK = "-c:a copy";
}
else 
{
    $audCHUNK = "-c:a libmp3lame -b:a $audBitRate -filter:a ""volume=2dB""";
}

if ( (($vidType -eq "h265") -or ($vidType -eq "hevc")) -and ($codec -eq "h264_nvenc") )
{
    $fullCommand = @"
ffmpeg $logLevel $clipStart -hwaccel cuda -i "$MKVFilePath" -fps_mode:v passthrough $tl $mapString $vidCHUNK $audCHUNK -c:s copy -y -metadata Title="$movieTitle" -metadata Comment="encoded by $myName" "$outputPath"
"@

}
else
{
    $fullCommand = @"
ffmpeg $logLevel $clipStart -i "$MKVFilePath" $tl $mapString $vidCHUNK $audCHUNK -c:s copy -y -metadata Title="$movieTitle" -metadata Comment="encoded by $myName" "$outputPath"
"@

}

return $fullCommand;

}

function LoadDLL($LocalDllPath)
{
    try   { [Reflection.Assembly]::LoadFile($LocalDllPath) | Out-Null; } 
    catch { } # do nothing Write-Host "`nType has already been added."; } 
}

function Get-FFMPEGDataTable()
    {
        $dt = $null;
        $dt  = New-Object System.Data.DataTable; $dt.TableName = "PARAMS";
        $dc5 = New-Object System.Data.DataColumn; $dc5.DataType = [System.Type]::GetType("System.String"); $dc5.ColumnName = ("MKVFilePath"); $dt.Columns.Add($dc5);
        $dc5 = New-Object System.Data.DataColumn; $dc5.DataType = [System.Type]::GetType("System.String"); $dc5.ColumnName = ("movieTitle"); $dt.Columns.Add($dc5);
        $dc5 = New-Object System.Data.DataColumn; $dc5.DataType = [System.Type]::GetType("System.String"); $dc5.ColumnName = ("outputPath"); $dt.Columns.Add($dc5);
        $dc5 = New-Object System.Data.DataColumn; $dc5.DataType = [System.Type]::GetType("System.String"); $dc5.ColumnName = ("codec"); $dt.Columns.Add($dc5);
        $dc5 = New-Object System.Data.DataColumn; $dc5.DataType = [System.Type]::GetType("System.String"); $dc5.ColumnName = ("vidBitRate"); $dt.Columns.Add($dc5);
        $dc5 = New-Object System.Data.DataColumn; $dc5.DataType = [System.Type]::GetType("System.String"); $dc5.ColumnName = ("vidMaxRate"); $dt.Columns.Add($dc5);
        $dc5 = New-Object System.Data.DataColumn; $dc5.DataType = [System.Type]::GetType("System.String"); $dc5.ColumnName = ("vidBufSize"); $dt.Columns.Add($dc5);
        $dc5 = New-Object System.Data.DataColumn; $dc5.DataType = [System.Type]::GetType("System.String"); $dc5.ColumnName = ("audBitRate"); $dt.Columns.Add($dc5);
        $dc5 = New-Object System.Data.DataColumn; $dc5.DataType = [System.Type]::GetType("System.String"); $dc5.ColumnName = ("vidScale"); $dt.Columns.Add($dc5);
        $dc5 = New-Object System.Data.DataColumn; $dc5.DataType = [System.Type]::GetType("System.String"); $dc5.ColumnName = ("lang"); $dt.Columns.Add($dc5);
        $dc5 = New-Object System.Data.DataColumn; $dc5.DataType = [System.Type]::GetType("System.String"); $dc5.ColumnName = ("clipStart"); $dt.Columns.Add($dc5);
        $dc5 = New-Object System.Data.DataColumn; $dc5.DataType = [System.Type]::GetType("System.String"); $dc5.ColumnName = ("clipLength"); $dt.Columns.Add($dc5);
        $dc5 = New-Object System.Data.DataColumn; $dc5.DataType = [System.Type]::GetType("System.String"); $dc5.ColumnName = ("recycleBin"); $dt.Columns.Add($dc5);
        $dc5 = New-Object System.Data.DataColumn; $dc5.DataType = [System.Type]::GetType("System.String"); $dc5.ColumnName = ("cropDetect"); $dt.Columns.Add($dc5);
        $dc5 = New-Object System.Data.DataColumn; $dc5.DataType = [System.Type]::GetType("System.String"); $dc5.ColumnName = ("cloneVid"); $dt.Columns.Add($dc5);
        $dc5 = New-Object System.Data.DataColumn; $dc5.DataType = [System.Type]::GetType("System.String"); $dc5.ColumnName = ("cloneAud"); $dt.Columns.Add($dc5);
        $dc5 = New-Object System.Data.DataColumn; $dc5.DataType = [System.Type]::GetType("System.String"); $dc5.ColumnName = ("extension"); $dt.Columns.Add($dc5);
        $dt.AcceptChanges();

        return , $dt;
    }
function Set-XLSXtoDataTable($EPPlusDLLPath, $SourceXLSXPath, $XLSXTabName)
    {
        LoadDLL -LocalDllPath $EPPlusDLLPath;
    
        [System.Data.DataTable]$dtClips = Get-FFMPEGDataTable;

        try
        {
            $xstm = New-Object System.IO.FileStream($SourceXLSXPath, [System.IO.FileMode]::Open);
            $ex = New-Object OfficeOpenXml.ExcelPackage($xstm);
            $wsFC = $ex.Workbook.Worksheets[$XLSXTabName];
            For ( $row = 2; $row -le 10000; $row++) 
            {
                if ($null -eq $wsFC.Cells["A" + $row.ToString()].Value) {break;}
                try { $MKVFilePath = $wsFC.Cells["A" + $row.ToString()].Value.ToString().Trim(); }      catch { $MKVFilePath = "?"; }
                try { $movieTitle = $wsFC.Cells["B" + $row.ToString()].Value.ToString().Trim(); } catch { $movieTitle = "?"; }
                try { $outputPath = $wsFC.Cells["C" + $row.ToString()].Value.ToString().Trim(); }       catch { $outputPath = "?"; }
                try { $codec = $wsFC.Cells["D" + $row.ToString()].Value.ToString().Trim(); }     catch { $codec = "?"; }
                try { $vidBitRate = $wsFC.Cells["E" + $row.ToString()].Value.ToString().Trim(); }     catch { $vidBitRate = "?"; }
                try { $vidMaxRate = $wsFC.Cells["F" + $row.ToString()].Value.ToString().Trim(); }     catch { $vidMaxRate = "?"; }
                try { $vidBufSize = $wsFC.Cells["G" + $row.ToString()].Value.ToString().Trim(); }    catch { $vidBufSize = "?"; }
                try { $audBitRate = $wsFC.Cells["H" + $row.ToString()].Value.ToString().Trim(); }    catch { $audBitRate = "?"; }
                try { $vidScale = $wsFC.Cells["I" + $row.ToString()].Value.ToString().Trim(); }        catch { $vidScale = "?"; }
                try { $lang = $wsFC.Cells["J" + $row.ToString()].Value.ToString().Trim(); }       catch { $lang = "?"; }
                try { $clipStart = $wsFC.Cells["K" + $row.ToString()].Value.ToString().Trim(); }        catch { $clipStart = "?"; }
                try { $clipLength = $wsFC.Cells["L" + $row.ToString()].Value.ToString().Trim(); }        catch { $clipLength = "?"; }
                try { $recycleBin = $wsFC.Cells["M" + $row.ToString()].Value.ToString().Trim(); }        catch { $recycleBin = "?"; }
                try { $cropDetect = $wsFC.Cells["N" + $row.ToString()].Value.ToString().Trim(); }        catch { $cropDetect = "?"; }
                try { $cloneVid = $wsFC.Cells["O" + $row.ToString()].Value.ToString().Trim(); }        catch { $cloneVid = "?"; }
                try { $cloneAud = $wsFC.Cells["P" + $row.ToString()].Value.ToString().Trim(); }        catch { $cloneVid = "?"; }
                try { $extension = $wsFC.Cells["Q" + $row.ToString()].Value.ToString().Trim(); }        catch { $extension = "mkv"; }
                    
                $drFC = [System.Data.DataRow];
                $drFC = $dtClips.NewRow();

                $drFC["MKVFilePath"]  = $MKVFilePath;
                $drFC["movieTitle"]   = $movieTitle;
                $drFC["outputPath"]   = $outputPath;
                $drFC["codec"]        = $codec;
                $drFC["vidBitRate"]   = $vidBitRate;
                $drFC["vidMaxRate"]   = $vidMaxRate;
                $drFC["vidBufSize"]   = $vidBufSize;
                $drFC["audBitRate"]   = $audBitRate;
                $drFC["vidScale"]     = $vidScale;
                $drFC["lang"]         = $lang;
                $drFC["clipStart"]    = $clipStart;
                $drFC["clipLength"]   = $clipLength;
                $drFC["recycleBin"]   = $recycleBin;
                $drFC["cropDetect"]   = $cropDetect;
                $drFC["cloneVid"]     = $cloneVid;
                $drFC["cloneAud"]     = $cloneAud;
                $drFC["extension"]     = $extension;

                $dtClips.Rows.Add($drFC);
                $dtClips.AcceptChanges();
            }
            return , $dtClips;
        }
        catch 
        {
            Write-Host -ForegroundColor Red $_.Exception|format-list -force;
        }
        finally 
        {
            $ex.Dispose();
            $xstm.Dispose()
        }
    }

function Set-JSONtoDataTable($filePath)
    {
        # Read and parse the JSON file
        $jsonData = Get-Content -Path $filePath -Raw | ConvertFrom-Json

        # Define your columns with appropriate types
        $dtClips = [System.Data.DataTable]::new()


        $columns = @(
            @{ Name = "MKVFilePath";  Type = [string] },
            @{ Name = "movieTitle";   Type = [string] },
            @{ Name = "outputPath";   Type = [string] },
            @{ Name = "codec";        Type = [string] },
            @{ Name = "vidBitRate";   Type = [string] },
            @{ Name = "vidMaxRate";   Type = [string] },
            @{ Name = "vidBufSize";   Type = [string] },
            @{ Name = "audBitRate";   Type = [string] },
            @{ Name = "vidScale";     Type = [string] },
            @{ Name = "lang";         Type = [string] },
            @{ Name = "clipStart";    Type = [string] },
            @{ Name = "clipLength";   Type = [string] },
            @{ Name = "recycleBin";   Type = [string] },
            @{ Name = "cropDetect";   Type = [string] },
            @{ Name = "cloneVid";     Type = [string] },
            @{ Name = "cloneAud";     Type = [string] },
            @{ Name = "extension";    Type = [string] }
        )

        foreach ($col in $columns) {
            $dtClips.Columns.Add($col.Name, $col.Type) | Out-Null
        }

        # Populate the DataTable
        foreach ($entry in $jsonData) {
            $row = $dtClips.NewRow()
            foreach ($col in $columns) {
                $name = $col.Name
                if ($null -ne $entry.$name) {
                    $row[$name] = $entry.$name
                } else {
                    $row[$name] = [DBNull]::Value
                }
            }
            $dtClips.Rows.Add($row)
        }
        $dtClips.AcceptChanges();

        # Verify
        #$dtClips | Format-Table

        return , $dtClips;
    }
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
   
clear-host;

if (-not (Test-Path $configFile)) {
    Write-Error "Config file not found: $configFile"
    exit 1
}

$ext  = (Get-Item $configFile).Extension;

# Track jobs
$jobs = @();
#$maxJobs = 4; #[Environment]::ProcessorCount - 1;
#[bool]$parallelJobs = $false;
$workItems = @();

[System.Data.DataTable]$dt;

switch ($ext) 
{

    ".xlsx" {
        $EPPlusDLLPath = "C:\Program Files\EPPlus\EPPlus.dll";
        $dt = Set-XLSXtoDataTable -EPPlusDLLPath $EPPlusDLLPath -SourceXLSXPath $configFile -XLSXTabName "Sheet1";
    }

    ".json" {
        $dt = Set-JSONtoDataTable -filePath $configFile;
    }

    default {
        Write-Error "Unsupported file type '$extension'. Must be .xlsx or .json."
        exit 1
    }
}
    # datatable populated, now do the work

    For ( $row = 0; $row -le $dt.Rows.Count - 1; $row++)
    {
        if (-not (Test-Path -LiteralPath $dt.Rows[$row]["MKVFilePath"]))
        {
            Write-Host "Missing MKV file: " + $dt.Rows[$row]["MKVFilePath"] + " moving on to next...";
        }
        else 
        {
            $workstring = (Get-FFMPEG_WorkCmd `
                -MKVFilePath $dt.Rows[$row]["MKVFilePath"] `
                -movieTitle $dt.Rows[$row]["movieTitle"] `
                -outputPath $dt.Rows[$row]["outputPath"] `
                -codec      $dt.Rows[$row]["codec"] `
                -vidBitRate $dt.Rows[$row]["vidBitRate"] `
                -vidMaxRate $dt.Rows[$row]["vidMaxRate"] `
                -vidBufSize $dt.Rows[$row]["vidBufSize"] `
                -audBitRate $dt.Rows[$row]["audBitRate"] `
                -vidScale   $dt.Rows[$row]["vidScale"] `
                -lang       $dt.Rows[$row]["lang"] `
                -clipStart  $dt.Rows[$row]["clipStart"] `
                -clipLength $dt.Rows[$row]["clipLength"] `
                -cropDetect $dt.Rows[$row]["cropDetect"] `
                -cloneVid   $dt.Rows[$row]["cloneVid"] `
                -extension   $dt.Rows[$row]["extension"]);

            if ( $dt.Rows[$row]["recycleBin"] -eq "1" )
            {
                $workstring += "*" + $dt.Rows[$row]["MKVFilePath"];
            }
            else {
                $workstring += "*NOTHING";
            }
            
            $workItems += $workstring;
        }
    }


    if ( $workItems.Length -gt 0 )
    {
        $sw = [System.Diagnostics.Stopwatch]::StartNew();

        if ( $parallelJobs -eq $true )
        {
            foreach ($item in $workItems) {
                $jobs += Start-Job -ScriptBlock {
                    param($cmd)
                    Invoke-Expression $cmd
                } -ArgumentList $item

                # Throttle jobs to avoid overloading CPU
                while ($jobs.Count -ge $maxJobs) {
                    $finished = $jobs | Wait-Job -Any;
                    $jobs = $jobs | Where-Object { $_.Id -ne $finished.Id }
                    Receive-Job $finished | Out-Null;
                    Remove-Job $finished;
                }    
            }

            $jobs | Wait-Job
            $jobs | ForEach-Object {
                Receive-Job $_ | Out-Null;
                Remove-Job $_;
        }
        }
        else 
        {
            foreach ($item in $workItems)
            {
                $pair = $item.Split("*");

                Write-Host ("`n" + $pair[0] + "`n");
                Invoke-Expression $pair[0];
                if ( $pair[1] -ne "NOTHING")
                {
                    Move-ToRecycleBin $pair[1];
                }
            }
        }

        $sw.Stop();

        if ( $parallelJobs -eq $true )
        {
            Write-Host "Parallel jobs elapsed time: $($sw.Elapsed.ToString())" -ForegroundColor Red;
        }
        else {
            Write-Host "Single jobs elapsed time: $($sw.Elapsed.ToString())" -ForegroundColor Yellow;
        }

        Write-Host "DONE" -ForegroundColor Green;
    }
    else {
        Write-Host "Nothing to Process" -ForegroundColor Red;
    }






Get-Variable -Exclude PWD,*Preference | Remove-Variable -EA 0;
