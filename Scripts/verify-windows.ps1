[CmdletBinding()]
param(
    [string]$Executable,
    [switch]$Render,
    [ValidateRange(10,600)][int]$TimeoutSeconds = 120
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
if (!$Executable) {
    $project = Join-Path $repo 'Windows\Darling.csproj'
    dotnet build $project -c Release -r win-x64 -p:SelfContained=true
    if ($LASTEXITCODE -ne 0) { throw "Build failed ($LASTEXITCODE)" }
    $Executable = Join-Path $repo 'Windows\bin\Release\net8.0-windows10.0.19041.0\win-x64\Darling.exe'
}
$exe = (Get-Item -LiteralPath $Executable -ErrorAction Stop).FullName
foreach ($mode in @('--self-test','--smoke-test')) {
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $exe
    $info.WorkingDirectory = Split-Path -Parent $exe
    $info.Arguments = $mode
    if ($Render -and $mode -eq '--self-test') { $info.Arguments += ' --render' }
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.StandardOutputEncoding = [Text.Encoding]::UTF8
    $info.StandardErrorEncoding = [Text.Encoding]::UTF8
    $process = [Diagnostics.Process]::Start($info)
    try {
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if (!$process.WaitForExit($TimeoutSeconds * 1000)) {
            $process.Kill()
            throw "Darling $mode did not exit after $TimeoutSeconds seconds."
        }
        $out = $stdout.GetAwaiter().GetResult()
        $err = $stderr.GetAwaiter().GetResult()
        Write-Output $out.Trim()
        if ($process.ExitCode -ne 0 -or $err -or $out -notmatch '(?m)^PASS ') {
            throw "Darling $mode failed ($($process.ExitCode)). $err"
        }
    } finally {
        $process.Dispose()
    }
}
