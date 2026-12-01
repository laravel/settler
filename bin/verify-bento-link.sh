#!/usr/bin/env bash
# Verifies that bin/link-to-bento.sh wired bento up correctly, and that
# running it twice is the same as running it once.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
BENTO=../bento

fail=0
ok()  { printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1"; fail=1; }

f="$BENTO/packer_templates/scripts/ubuntu/homestead.sh"
[ -f "$f" ] && ok "$f exists" || bad "$f exists"
if [ -f "$f" ] && [ "$f" -ef "scripts/ubuntu.sh" ]; then
  ok "$f is hard-linked to scripts/ubuntu.sh"
else
  bad "$f is hard-linked to scripts/ubuntu.sh"
fi

for stale in homestead_amd64.sh homestead_arm.sh; do
  if [ -e "$BENTO/packer_templates/scripts/ubuntu/$stale" ]; then
    bad "stale $stale removed"
  else
    ok "stale $stale removed"
  fi
done

builder="$BENTO/packer_templates/pkr-builder.pkr.hcl"
if grep -qF '${path.root}/scripts/${var.os_name}/homestead.sh' "$builder"; then
  ok "pkr-builder.pkr.hcl points at the templated homestead.sh"
else
  bad "pkr-builder.pkr.hcl points at the templated homestead.sh"
fi
if grep -qF 'ubuntu/homestead_amd64.sh' "$builder"; then
  bad "pkr-builder.pkr.hcl no longer hardcodes ubuntu"
else
  ok "pkr-builder.pkr.hcl no longer hardcodes ubuntu"
fi

sources="$BENTO/packer_templates/pkr-sources.pkr.hcl"
if grep -qF '524288' "$sources"; then
  ok "disk_size raised to 524288"
else
  bad "disk_size raised to 524288"
fi

# /tmp is a tmpfs on Ubuntu 26.04, so a whiteout file there never
# zeroes the disk. minimize.sh must write it on the root filesystem.
minimize="$BENTO/packer_templates/scripts/_common/minimize.sh"
if grep -qF 'of=/var/tmp/whitespace' "$minimize" && ! grep -qF '/tmp/whitespace' <(grep -vF '/var/tmp/whitespace' "$minimize"); then
  ok "minimize.sh zeroes root free space via /var/tmp, not tmpfs /tmp"
else
  bad "minimize.sh zeroes root free space via /var/tmp, not tmpfs /tmp"
fi

# Idempotency: a second run must not change anything.
before=$(shasum "$builder" "$sources" "$minimize")
./bin/link-to-bento.sh >/dev/null 2>&1
after=$(shasum "$builder" "$sources" "$minimize")
if [ "$before" = "$after" ]; then
  ok "link-to-bento.sh is idempotent"
else
  bad "link-to-bento.sh is idempotent"
fi

echo
if [ "$fail" -eq 0 ]; then echo "ALL CHECKS PASSED"; else echo "SOME CHECKS FAILED"; fi
exit "$fail"
