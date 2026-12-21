param([string]$GameRoot,[switch]$Auto)
# 2026-12-20  Update checker for the KOF XIII Trainer.
#
# Without -Auto it only LOOKS: it asks GitHub for the newest release and, when that is newer than the
# build you are running, leaves one small text file the trainer reads. Nothing is downloaded.
#
# With -Auto (the in-game F9 path, opt-in via an updates.auto file) it also downloads the release,
# checks it against the SHA-256 the release publishes, WAITS for the game to exit, and then hands the
# files to the installer. It waits because a DLL cannot be replaced while the game has it loaded.
#
# Either way game.exe makes no network request of its own - this script does, and only when run.
#
# Versions are build dates written MM DD YYYY (12202026). That form does not sort, so every
# comparison converts to a YYYYMMDD key first: otherwise a January build reads as older than a
# December one.
$ErrorActionPreference='Stop'
$Repo='PERFECTCOMBO/KOFXIII-Trainer-Hitboxes'

function VersionKey([string]$v){ # MMDDYYYY -> YYYYMMDD, 0 if it is not a date in that form
 if($v -notmatch '^\d{8}$'){return 0}
 $mm=[int]$v.Substring(0,2);$dd=[int]$v.Substring(2,2);$yy=[int]$v.Substring(4,4)
 if($mm -lt 1 -or $mm -gt 12 -or $dd -lt 1 -or $dd -gt 31 -or $yy -lt 2000){return 0}
 return $yy*10000 + $mm*100 + $dd }

function FileHash([string]$path){
 $stream=[IO.File]::OpenRead($path);$algorithm=[Security.Cryptography.SHA256]::Create()
 try{return [BitConverter]::ToString($algorithm.ComputeHash($stream)).Replace('-','').ToLowerInvariant()}finally{$algorithm.Dispose();$stream.Dispose()} }

function GameRunning([string]$root){
 return [bool](Get-Process | Where-Object {try{$_.Path -and $_.Path.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase)}catch{$false}}) }

try {
 # When the game launches this, the script is sitting in <game>\KOF13ComboCreator, so the game folder
 # is its parent. That inference matters: in -Auto mode there is nobody to answer a prompt.
 if(!$GameRoot){
  $guess=Split-Path -Parent $PSScriptRoot
  if($guess -and (Test-Path -LiteralPath (Join-Path $guess 'game.exe'))){$GameRoot=$guess} }
 if(!$GameRoot){
  if($Auto){throw 'Could not work out the game folder. Run UPDATE.cmd by hand once.'}
  $GameRoot=Read-Host 'Paste your XIII Global Match game folder (Steam > Manage > Browse local files)' }
 $root=[IO.Path]::GetFullPath($GameRoot.Trim().Trim('"')).TrimEnd('\')
 if(!(Test-Path -LiteralPath (Join-Path $root 'game.exe'))){throw 'game.exe was not found in that folder.'}

 $modDir=Join-Path $root 'KOF13ComboCreator'
 $stamp=Join-Path $modDir 'last-version.txt'
 $installed=if(Test-Path -LiteralPath $stamp){(Get-Content -LiteralPath $stamp -Raw).Trim()}else{''}
 $installedKey=VersionKey $installed
 if($installed){Write-Host "Installed build: $installed"}else{Write-Host 'Installed build: unknown (the mod has not run yet)'}

 [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
 $headers=@{'User-Agent'='KOFXIII-Trainer-Updater';'Accept'='application/vnd.github+json'}
 Write-Host "Checking $Repo for a newer release..."
 $release=Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest" -Headers $headers -TimeoutSec 20

 # Three spellings, because the repo's own history uses two of them: a bare MMDDYYYY tag
 # (v12202026), the older dated style (v2026.11.09c -> 11092026), or a VERSION: line in the notes.
 $latest=''
 if($release.tag_name -match '(\d{8})'){$latest=$matches[1]}
 elseif($release.tag_name -match '(\d{4})\.(\d{2})\.(\d{2})'){$latest=$matches[2]+$matches[3]+$matches[1]}
 elseif($release.body -match 'VERSION:\s*(\d{8})'){$latest=$matches[1]}
 $latestKey=VersionKey $latest
 if($latestKey -eq 0){Write-Host "Newest release '$($release.tag_name)' carries no date version; nothing to compare.";exit 0}
 Write-Host "Newest release: $latest ($($release.tag_name))"

 # Keep a copy beside the game so the in-game F9 path has a fixed, known file to launch.
 New-Item -ItemType Directory -Force $modDir | Out-Null
 if($PSScriptRoot -ne $modDir){
  foreach($f in @('Update.ps1','UPDATE.cmd')){
   $src=Join-Path $PSScriptRoot $f
   if(Test-Path -LiteralPath $src){Copy-Item -LiteralPath $src -Destination (Join-Path $modDir $f) -Force} }
  Write-Host 'Copied the updater beside the game for next time.' }

 $availPath=Join-Path $modDir 'update-available.txt'
 if($latestKey -le $installedKey){
  Write-Host 'You are up to date.'
  if(Test-Path -LiteralPath $availPath){Remove-Item -LiteralPath $availPath -Force;Write-Host 'Cleared an old update notice.'}
  exit 0 }

 # The note is text from a web page shown inside the game, so it gets flattened to one short,
 # printable line before it goes anywhere near the overlay.
 $note=''
 if($release.body){
  $first=($release.body -split "`n" | Where-Object {$_.Trim() -and $_ -notmatch '^VERSION:'} | Select-Object -First 1)
  if($first){$note=($first -replace '[^\x20-\x7E]',' ').Trim(' ','#','*','-')}
  if($note.Length -gt 90){$note=$note.Substring(0,90)} }
 if(!$note){$note='run UPDATE.cmd with the game closed'}

 Set-Content -LiteralPath $availPath -Value @($latest,$note) -Encoding UTF8
 Write-Host ''
 Write-Host "Update available: $latest"
 Write-Host "  $note"
 Write-Host "  $($release.html_url)"

 if(!$Auto){
  Write-Host ''
  Write-Host 'Nothing was downloaded or changed. Get the release zip from the link above, then run INSTALL.cmd with the game closed.'
  Write-Host 'The mod will mention this in the bottom-left corner next time you play.'
  exit 0 }

 # ---- -Auto from here: download, verify, wait for the game to close, install ----
 $asset=$release.assets | Where-Object {$_.name -like '*.zip' -and $_.name -notlike '*Source*'} | Select-Object -First 1
 if(!$asset){throw 'That release has no installable zip attached.'}
 $work=Join-Path $env:TEMP "kof13-update-$latest"
 New-Item -ItemType Directory -Force $work | Out-Null
 $zip=Join-Path $work $asset.name
 Write-Host ''
 Write-Host "Downloading $($asset.name) ($([math]::Round($asset.size/1MB,1)) MB)..."
 Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -Headers @{'User-Agent'='KOFXIII-Trainer-Updater'} -TimeoutSec 600

 # Verify against the hash the release publishes. No hash published means no way to tell a good
 # download from a bad one, so stop rather than install something unchecked.
 $hashAsset=$release.assets | Where-Object {$_.name -like "$($asset.name).sha256*"} | Select-Object -First 1
 if(!$hashAsset){throw "That release publishes no .sha256 for $($asset.name); refusing to install it unchecked. Download it yourself and run INSTALL.cmd."}
 $expected=((Invoke-WebRequest -Uri $hashAsset.browser_download_url -Headers @{'User-Agent'='KOFXIII-Trainer-Updater'} -TimeoutSec 60).Content -replace '[^0-9a-fA-F]','').ToLowerInvariant()
 if($expected.Length -lt 64){throw 'The published checksum could not be read.'}
 $expected=$expected.Substring(0,64)
 $actual=FileHash $zip
 if($actual -ne $expected){throw "Checksum mismatch. Expected $expected, got $actual. Nothing was installed."}
 Write-Host 'Checksum verified.'

 Write-Host 'Waiting for the game to close...'
 $waited=0
 while(GameRunning $root){Start-Sleep -Seconds 5;$waited+=5;if($waited -gt 7200){throw 'Gave up waiting for the game to close.'}}
 Start-Sleep -Seconds 3   # let Steam finish releasing file handles

 $extract=Join-Path $work 'extracted'
 if(Test-Path -LiteralPath $extract){Remove-Item -LiteralPath $extract -Recurse -Force}
 Expand-Archive -LiteralPath $zip -DestinationPath $extract -Force
 $setup=Get-ChildItem -LiteralPath $extract -Recurse -Filter 'Setup.ps1' | Select-Object -First 1
 if(!$setup){throw 'The release zip has no Setup.ps1 in it.'}
 Write-Host 'Installing...'
 & $setup.FullName -Action Install -GameRoot $root
 Write-Host ''
 Write-Host "Updated to $latest. Start the game and the corner will confirm the new build."
} catch {
 Write-Host "Update failed: $($_.Exception.Message)" -ForegroundColor Red
 Write-Host 'Nothing was changed by the check itself; if the installer ran, it rolls its own changes back.'
 if($Auto){Start-Sleep -Seconds 20}
 exit 1 }
