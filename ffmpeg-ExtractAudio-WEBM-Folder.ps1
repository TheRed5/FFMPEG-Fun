
# Specify the folder path
[CmdletBinding()]
param(
    $folderPath = "C:\Video\Audio\My Artist\My Album",
    $fileType = ".flac",
    $compressionLevel = 12
)

Clear-Host;

# Get the list of .txt files in the folder
$files = Get-ChildItem -Path $folderPath -File -Recurse -Include "*.webm","*.mkv","*.mp4","*.wav";

# Track jobs
$jobs = @();

$maxJobs = 8; #[Environment]::ProcessorCount - 1;

$sw = [System.Diagnostics.Stopwatch]::StartNew();

# Loop through each file and output its name
foreach ($file in $files) {
    Write-Host $file.FullName;
    $curTrack = $file.FullName;
    $newTrack = [System.IO.Path]::ChangeExtension($curTrack, $fileType);

   #ffmpeg -v quiet -stats -i "$curTrack" -vn -c:a flac -compression_level $compressionLevel -y "$newTrack"

    # Start a background job for each conversion
        $jobs += Start-Job -ScriptBlock {
            param($curTrack,$newTrack,$compressionLevel)
            ffmpeg -v quiet -stats -i "$curTrack" -vn -c:a flac -compression_level $compressionLevel -y "$newTrack"
        } -ArgumentList $curTrack,$newTrack,$compressionLevel;

        # Throttle jobs to avoid overloading CPU
        while ($jobs.Count -ge $maxJobs) {
            $finished = $jobs | Wait-Job -Any;
            $jobs = $jobs | Where-Object { $_.Id -ne $finished.Id }
            Receive-Job $finished | Out-Null;
            Remove-Job $finished;
        }
}

#$sw.Stop()
#Write-Host "Single-threaded elapsed time: $($sw.Elapsed.ToString())"

# Wait for remaining jobs
$jobs | Wait-Job
$jobs | ForEach-Object {
    Receive-Job $_ | Out-Null;
    Remove-Job $_;
}

# Stopwatch stop
$sw.Stop();
Write-Host "Parallel jobs elapsed time: $($sw.Elapsed.ToString())";



