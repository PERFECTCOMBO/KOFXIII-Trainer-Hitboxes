param([string]$GameRoot)
# 2026-12-20  Notify-only update check for the KOF XIII Trainer.
#
# This is the ONLY part of the mod that talks to the network, and it is a separate script you run on
# purpose - game.exe never makes a request.  It downloads nothing and installs nothing.  All it does
# is ask GitHub what the newest release is and, if that is newer than the build you are running,
# leave one small text file behind so the mod can mention it in the corner next time you play.
#
# Versions are build dates written MM DD YYYY (12202026).  That form does not sort, so every
# comparison below converts to a YYYYMMDD key first - without that, a January 2027 build would look
# older than a December 2026 one.
$ErrorActionPreference='Stop'
$Repo='PERFECTCOMBO/KOFXIII-Trainer-Hitboxes'

function VersionKey([string]$v){ # MMDDYYYY -> YYYYMMDD, 0 if it is not a date in that form
 if($v -notmatch '^\d{8}$'){return 0}
 $mm=[int]$v.Substring(0,2);$dd=[int]$v.Substring(2,2);$yy=[int]$v.Substring(4,4)
 if($mm -lt 1 -or $mm -gt 12 -or $dd -lt 1 -or $dd -gt 31 -or $yy -lt 2000){return 0}
 return $yy*10000 + $mm*100 + $dd }

try {
 if(!$GameRoot){$GameRoot=Read-Host 'Paste your XIII Global Match game folder (Steam > Manage > Browse local files)'}
 $root=[IO.Path]::GetFullPath($GameRoot.Trim().Trim('"')).TrimEnd('\')
 if(!(Test-Path -LiteralPath (Join-Path $root 'game.exe'))){throw 'game.exe was not found in that folder.'}

 # The build that actually ran here last writes its own version down at startup, so this is the
 # installed version as observed, not as recorded by an installer that may have been bypassed.
 $modDir=Join-Path $root 'KOF13ComboCreator'
 $stamp=Join-Path $modDir 'last-version.txt'
 $installed=if(Test-Path -LiteralPath $stamp){(Get-Content -LiteralPath $stamp -Raw).Trim()}else{''}
 $installedKey=VersionKey $installed
 if($installed){Write-Host "Installed build: $installed"}else{Write-Host 'Installed build: unknown (the mod has not run yet)'}

 [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
 Write-Host "Checking $Repo for a newer release..."
 $release=Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest" -Headers @{'User-Agent'='KOFXIII-Trainer-Updater';'Accept'='application/vnd.github+json'} -TimeoutSec 20

 # The version is an 8-digit date: in the tag if the release is tagged that way, otherwise on a
 # "VERSION: 12202026" line in the release notes.  Older tags (v0.2.0-beta.7) simply have neither.
 # Three spellings, because the repo's own history uses two of them: a bare MMDDYYYY tag
 # (v12202026), the older dated style (v2026.11.09c -> 11092026), or a VERSION: line in the notes.
 $latest=''
 if($release.tag_name -match '(\d{8})'){$latest=$matches[1]}
 elseif($release.tag_name -match '(\d{4})\.(\d{2})\.(\d{2})'){$latest=$matches[2]+$matches[3]+$matches[1]}
 elseif($release.body -match 'VERSION:\s*(\d{8})'){$latest=$matches[1]}
 $latestKey=VersionKey $latest
 if($latestKey -eq 0){Write-Host "Newest release '$($release.tag_name)' carries no date version; nothing to compare.";exit 0}
 Write-Host "Newest release: $latest ($($release.tag_name))"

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

 New-Item -ItemType Directory -Force $modDir | Out-Null
 Set-Content -LiteralPath $availPath -Value @($latest,$note) -Encoding UTF8
 Write-Host ''
 Write-Host "Update available: $latest"
 Write-Host "  $note"
 Write-Host "  $($release.html_url)"
 Write-Host ''
 Write-Host 'Nothing was downloaded or changed. Get the release zip from the link above, then run INSTALL.cmd with the game closed.'
 Write-Host 'The mod will mention this in the bottom-left corner next time you play.'
} catch {
 Write-Host "Update check failed: $($_.Exception.Message)"
 Write-Host 'Nothing was changed.'
 exit 1 }
