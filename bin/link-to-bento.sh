#!/usr/bin/env bash
# Wire settler's provisioning scripts into a sibling chef/bento checkout.
# Safe to re-run: the templates are restored from git before the seds apply.
set -euo pipefail

cd "$(dirname "$0")/.."
BENTO=../bento

if [ ! -d "$BENTO/.git" ]; then
  echo "error: expected a chef/bento git checkout at $BENTO" >&2
  exit 1
fi

# The seds below are not idempotent. Restore first so this script can run
# repeatedly against an already-modified bento checkout.
git -C "$BENTO" checkout -- \
  packer_templates/pkr-builder.pkr.hcl \
  packer_templates/pkr-sources.pkr.hcl \
  packer_templates/scripts/_common/motd.sh \
  packer_templates/scripts/_common/minimize.sh

# Remove the per-arch scripts the old version of this file used to create.
rm -f "$BENTO"/packer_templates/scripts/ubuntu/homestead_amd64.sh \
      "$BENTO"/packer_templates/scripts/ubuntu/homestead_arm.sh

# Arch is resolved at runtime inside the script, so one file serves both.
/bin/ln -f scripts/ubuntu.sh "$BENTO"/packer_templates/scripts/ubuntu/homestead.sh

echo " " > "$BENTO"/packer_templates/scripts/_common/motd.sh

# Swap bento's cleanup script for ours. ${var.os_name} resolves from the
# pkrvars file, so this points ubuntu builds at ubuntu/homestead.sh.
sed -i.bak 's|${var.os_name}/cleanup_${var.os_name}.sh|${var.os_name}/homestead.sh|' \
  "$BENTO"/packer_templates/pkr-builder.pkr.hcl

# Raise disk_size from 64 GiB to 512 GiB. The default lives in pkr-sources, not
# pkr-variables; pkr-variables only declares disk_size with a null default.
sed -i.bak 's/65536/524288/' "$BENTO"/packer_templates/pkr-sources.pkr.hcl

# Zero the root filesystem's free space somewhere that is actually on it.
# bento's minimize.sh writes its whiteout file to /tmp, but /tmp is a tmpfs on
# Ubuntu 26.04, so dd filled RAM and left the disk's free blocks
# holding deleted build data. Compaction can't drop those blocks, which added
# up to 4.5 GiB to the box (and a different amount each build).
sed -i.bak 's|/tmp/whitespace|/var/tmp/whitespace|g' \
  "$BENTO"/packer_templates/scripts/_common/minimize.sh

rm -f "$BENTO"/packer_templates/*.bak "$BENTO"/packer_templates/scripts/_common/*.bak

echo "linked. bento is ready for: packer build -var-file=os_pkrvars/ubuntu/... ./packer_templates"
