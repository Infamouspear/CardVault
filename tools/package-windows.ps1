param([string]$ReleaseRoot = '', [string]$OutputRoot = '', [string]$RuntimeDir = '')
$ErrorActionPreference='Stop'
$project=Split-Path -Parent $PSScriptRoot
if(!$ReleaseRoot){$ReleaseRoot=Join-Path $project 'build\windows\x64\runner\Release'}
if(!$OutputRoot){$OutputRoot=Join-Path $project 'dist'}
$match=[regex]::Match((Get-Content -LiteralPath (Join-Path $project 'pubspec.yaml') -Raw),'(?m)^version:\s*(\d+\.\d+\.\d+)\+(\d+)')
if(!$match.Success){throw 'Version must contain a semantic version and Android build number.'}
$version=$match.Groups[1].Value;$build=$match.Groups[2].Value
if(!$RuntimeDir){
  $vswhere=Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
  $vs=& $vswhere -latest -products '*' -property installationPath
  $runtimes=@(Get-ChildItem -LiteralPath (Join-Path $vs 'VC\Redist\MSVC') -Filter vcruntime140.dll -Recurse | Where-Object {$_.FullName -match '\\x64\\Microsoft\.VC.*\.CRT\\' -and $_.FullName -notmatch '\\onecore\\'})
  if(!$runtimes){throw 'Redistributable x64 Visual C++ runtime was not found.'}
  $RuntimeDir=$runtimes[-1].DirectoryName
}
Copy-Item -Path (Join-Path $RuntimeDir '*.dll') -Destination $ReleaseRoot -Force
Copy-Item -LiteralPath (Join-Path $project 'assets\fonts\OFL.txt') -Destination (Join-Path $ReleaseRoot 'FONT-LICENSE.txt') -Force
$iscc=Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'
if(!(Test-Path -LiteralPath $iscc)){throw 'Inno Setup 6 is required.'}
& $iscc "/DAppVersion=$version" "/DBuildNumber=$build" "/DReleaseRoot=$ReleaseRoot" "/DOutputRoot=$OutputRoot" (Join-Path $PSScriptRoot 'windows-installer.iss')
if($LASTEXITCODE -ne 0){throw 'Installer build failed.'}
