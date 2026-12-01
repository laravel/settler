# https://docs.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_execution_policies
# Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser

$bento = "..\bento"

if (-not (Test-Path "$bento\.git")) {
    Write-Error "expected a chef/bento git checkout at $bento"
    exit 1
}

# The seds below are not idempotent. Restore first so this script can run
# repeatedly against an already-modified bento checkout.
git -C $bento checkout -- `
    packer_templates/pkr-builder.pkr.hcl `
    packer_templates/pkr-sources.pkr.hcl `
    packer_templates/scripts/_common/motd.sh `
    packer_templates/scripts/_common/minimize.sh

# Remove the per-arch scripts the old version of this file used to create.
Remove-Item -Force -ErrorAction SilentlyContinue `
    "$bento\packer_templates\scripts\ubuntu\homestead_amd64.sh", `
    "$bento\packer_templates\scripts\ubuntu\homestead_arm.sh"

# Arch is resolved at runtime inside the script, so one file serves both.
New-Item -Path "$bento\packer_templates\scripts\ubuntu\homestead.sh" -ItemType SymbolicLink -Value .\scripts\ubuntu.sh -Force

Set-Content -Path "$bento\packer_templates\scripts\_common\motd.sh" -Value " "

# Swap bento's cleanup script for ours. ${var.os_name} resolves from the pkrvars file.
$builder = "$bento\packer_templates\pkr-builder.pkr.hcl"
(Get-Content -Path $builder -Raw).Replace(
    '${var.os_name}/cleanup_${var.os_name}.sh',
    '${var.os_name}/homestead.sh'
) | Set-Content -NoNewline -Path $builder

# Raise disk_size from 64 GiB to 512 GiB. The default lives in pkr-sources, not
# pkr-variables; pkr-variables only declares disk_size with a null default.
$sources = "$bento\packer_templates\pkr-sources.pkr.hcl"
(Get-Content -Path $sources -Raw).Replace('65536', '524288') | Set-Content -NoNewline -Path $sources

# Zero the root filesystem's free space somewhere that is actually on it: /tmp
# is a tmpfs on Ubuntu 26.04, so bento's /tmp/whitespace never reached the
# disk and the box kept the deleted build data.
$minimize = "$bento\packer_templates\scripts\_common\minimize.sh"
(Get-Content -Path $minimize -Raw).Replace('/tmp/whitespace', '/var/tmp/whitespace') | Set-Content -NoNewline -Path $minimize
