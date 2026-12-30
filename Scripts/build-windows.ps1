[CmdletBinding()]
param([switch]$Package)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$project = Join-Path $repo 'Windows\Darling.csproj'
$build = Join-Path $repo 'build'
$stage = Join-Path $build ('win-' + [guid]::NewGuid().ToString('N'))
$publish = Join-Path $stage 'Darling-win-x64'
$archive = 'Darling-0.1.0-41-win-x64.zip'
dotnet publish $project -c Release -r win-x64 --self-contained true -o $publish -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true -p:DebugType=None
if ($LASTEXITCODE -ne 0) { throw "Publish failed ($LASTEXITCODE)" }
$exe = Join-Path $publish 'Darling.exe'
if ((Get-Item -LiteralPath $exe).VersionInfo.FileVersion -ne '0.1.0.41') { throw 'Unexpected Windows build number' }
$lic = Join-Path $publish 'Licenses'
New-Item -Path $lic -ItemType Directory | Out-Null
$packages = if ($env:NUGET_PACKAGES) { $env:NUGET_PACKAGES } else { Join-Path $HOME '.nuget\packages' }
$assets = Get-Content -Raw -LiteralPath (Join-Path $repo 'Windows\obj\project.assets.json') | ConvertFrom-Json
$source = $assets.packageFolders.PSObject.Properties.Name | Select-Object -First 1
if ($source) { $packages = $source }
$runtime = ([xml](Get-Content -Raw -LiteralPath $project)).Project.ItemGroup.FrameworkReference.RuntimeFrameworkVersion
$core = Join-Path $packages "microsoft.netcore.app.runtime.win-x64\$runtime"
$desktop = Join-Path $packages "microsoft.windowsdesktop.app.runtime.win-x64\$runtime"
Copy-Item -LiteralPath (Join-Path $core 'LICENSE.TXT') -Destination (Join-Path $lic 'dotnet.txt')
Copy-Item -LiteralPath (Join-Path $core 'THIRD-PARTY-NOTICES.TXT') -Destination $lic
Copy-Item -LiteralPath (Join-Path $desktop 'LICENSE') -Destination (Join-Path $lic 'windowsdesktop.txt')
Copy-Item -LiteralPath (Join-Path $repo 'Windows\README.md') -Destination $publish
& (Join-Path $PSScriptRoot 'verify-windows.ps1') -Executable $exe
Write-Output $exe
if (!$Package) { return }

# Validate a freshly extracted archive before replacing the distribution file.
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = Join-Path $stage $archive
[IO.Compression.ZipFile]::CreateFromDirectory($publish,$zip,[IO.Compression.CompressionLevel]::Optimal,$true)
$qa = Join-Path $stage 'unpacked'
[IO.Compression.ZipFile]::ExtractToDirectory($zip,$qa)
$copy = Join-Path $qa 'Darling-win-x64\Darling.exe'
if ((Get-FileHash -LiteralPath $exe).Hash -ne (Get-FileHash -LiteralPath $copy).Hash) { throw 'Archive mismatch' }
& (Join-Path $PSScriptRoot 'verify-windows.ps1') -Executable $copy
$destination = Join-Path $repo "dist\$archive"
Copy-Item -LiteralPath $zip -Destination $destination
$sha = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash.ToLowerInvariant()
$manifest = Join-Path $repo 'SHA256SUMS'
$entries = @([IO.File]::ReadAllLines($manifest) | Where-Object { !$_.EndsWith("  dist/$archive") }) + "$sha  dist/$archive"
[IO.File]::WriteAllText($manifest, ($entries -join "`n") + "`n", (New-Object Text.UTF8Encoding($false)))
Write-Output "SHA-256 $sha  dist/$archive"
