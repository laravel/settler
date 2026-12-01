#!/usr/bin/env bash
# Static invariants for settler's provisioning scripts.
# Run from the repo root: ./bin/verify-scripts.sh
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1

fail=0
ok()  { printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1"; fail=1; }

# assert_has FILE SUBSTRING DESCRIPTION -- literal substring, not a regex
assert_has() {
  if grep -qF -- "$2" "$1"; then ok "$3"; else bad "$3"; fi
}

# assert_lacks FILE SUBSTRING DESCRIPTION -- literal substring, not a regex
assert_lacks() {
  if grep -qF -- "$2" "$1"; then bad "$3"; else ok "$3"; fi
}

# php85_pkgs FILE -- emit each package token from the PHP 8.5 install block
php85_pkgs() {
  sed -n '/^  # PHP 8\.5$/,/^$/p' "$1" | grep -oE 'php8\.5[a-z0-9.-]*'
}

echo "== shellcheck =="
for f in scripts/*.sh bin/*.sh; do
  if shellcheck -S error "$f"; then ok "shellcheck -S error $f"; else bad "shellcheck -S error $f"; fi
done

echo "== layout =="
[ -f scripts/ubuntu.sh ] && ok "scripts/ubuntu.sh exists" || bad "scripts/ubuntu.sh exists"
[ -e scripts/amd64.sh ] && bad "scripts/amd64.sh is gone" || ok "scripts/amd64.sh is gone"
[ -e scripts/arm.sh ]   && bad "scripts/arm.sh is gone"   || ok "scripts/arm.sh is gone"

echo "== ubuntu.sh =="
# The ondrej Launchpad PPA publishes no 26.04 (resolute) suite; packages.sury.org does.
assert_has   scripts/ubuntu.sh 'packages.sury.org' 'ubuntu uses the sury repo'
assert_lacks scripts/ubuntu.sh 'ppa:ondrej/php'    'ubuntu no longer uses the ondrej PPA'
assert_has   scripts/ubuntu.sh 'php8.5-pgsql'   'ubuntu has php8.5-pgsql'
assert_has   scripts/ubuntu.sh 'php8.5-phpdbg'  'ubuntu has php8.5-phpdbg'
assert_has   scripts/ubuntu.sh 'php8.5-xdebug'  'ubuntu has php8.5-xdebug'
assert_lacks scripts/ubuntu.sh 'php8.5-opcache' 'ubuntu does not request php8.5-opcache (no such package)'

echo "== ubuntu.sh php 8.6 default =="
assert_has   scripts/ubuntu.sh '  # PHP 8.6'                         'ubuntu has a PHP 8.6 block'
assert_has   scripts/ubuntu.sh 'php8.6-pgsql'                        'ubuntu has php8.6-pgsql'
assert_has   scripts/ubuntu.sh 'php8.6-fpm'                          'ubuntu has php8.6-fpm'
assert_lacks scripts/ubuntu.sh 'php8.6-opcache'                      'ubuntu does not request php8.6-opcache (no such package)'
assert_lacks scripts/ubuntu.sh 'PHP86_OPTIONAL_PKGS='                'ubuntu no longer uses the apt-only 8.6 extension loop'
assert_has   scripts/ubuntu.sh 'PIE_SHA256='                         'ubuntu pins PIE by checksum'
assert_has   scripts/ubuntu.sh 'sha256sum -c -'                      'ubuntu verifies the PIE download'
assert_has   scripts/ubuntu.sh 'php_ext 8.6 xdebug '                 'ubuntu installs 8.6 xdebug via apt/PIE/pecl'
assert_has   scripts/ubuntu.sh 'php_ext 8.6 redis '                  'ubuntu installs 8.6 redis via apt/PIE/pecl'
assert_has   scripts/ubuntu.sh 'php_ext 8.6 imagick '                'ubuntu installs 8.6 imagick via apt/PIE/pecl'
assert_has   scripts/ubuntu.sh 'php_ext 8.6 memcached '              'ubuntu installs 8.6 memcached via apt/PIE/pecl'
assert_has   scripts/ubuntu.sh '--with-php-config="/usr/bin/php-config$1"' 'ubuntu targets PIE at the right PHP'
assert_has   scripts/ubuntu.sh 'phpenmod -v "$1" -s ALL "$2"'        'ubuntu enables self-built extensions'
assert_has   scripts/ubuntu.sh 'update-alternatives --set php /usr/bin/php8.6' 'ubuntu defaults php to 8.6'
assert_has   scripts/ubuntu.sh 'a2enconf php8.6-fpm'                 'apache uses php8.6-fpm'
assert_has   scripts/ubuntu.sh 'systemctl disable php8.5-fpm'        'ubuntu disables the now-non-default 8.5 FPM'
assert_lacks scripts/ubuntu.sh 'systemctl disable php8.6-fpm'        'ubuntu leaves the default 8.6 FPM enabled'
assert_has   scripts/ubuntu.sh 'service php8.6-fpm restart'          'ubuntu restarts the default 8.6 FPM'
assert_lacks scripts/ubuntu.sh 'service php8.4-fpm restart'          'ubuntu has no stale 8.4 FPM restart'

# www.postgresql.org intermittently drops TLS; with no set -e a failed key
# fetch silently yields a box without PostgreSQL.
assert_lacks scripts/ubuntu.sh 'curl -fsSL https://www.postgresql.org' 'ubuntu retries the PostgreSQL key fetch'
assert_lacks scripts/ubuntu.sh 'curl -fsSL https://packages.sury.org'  'ubuntu retries the sury key fetch'
assert_lacks scripts/ubuntu.sh 'curl -fsSL https://deb.nodesource.com' 'ubuntu retries the nodesource key fetch'

echo "== ubuntu.sh runs under bento's 'sudo -S -E sh -eux' =="
# bento ignores the shebang and runs the script with dash, with errexit on.
if shellcheck -s sh -S warning -i SC3010,SC3014 scripts/ubuntu.sh >/dev/null; then
  ok "ubuntu.sh has no bash-only [[ ]] / == (dash would take the wrong branch)"
else
  bad "ubuntu.sh has no bash-only [[ ]] / == (dash would take the wrong branch)"
fi
# 26.04's sudo-rs does not keep HOME=/home/vagrant under -E, so composer (run as
# root) never creates /home/vagrant/.config and the chown aborts the build.
assert_has   scripts/ubuntu.sh 'mkdir -p /home/vagrant/.config && chown -R vagrant:vagrant /home/vagrant/.config' 'ubuntu creates /home/vagrant/.config before chowning it'
assert_lacks scripts/ubuntu.sh '-name *.log' 'ubuntu quotes the find -name glob'

echo "== ubuntu.sh node / databases =="
assert_has   scripts/ubuntu.sh 'node_26.x'                           'ubuntu uses Node 26 LTS'
assert_lacks scripts/ubuntu.sh 'node_21.x'                           'ubuntu dropped Node 21'
assert_has   scripts/ubuntu.sh 'postgresql-18 '                      'ubuntu installs PostgreSQL 18'
assert_has   scripts/ubuntu.sh '/etc/postgresql/18/main'             'ubuntu configures PostgreSQL 18'
assert_lacks scripts/ubuntu.sh 'postgresql-16'                       'ubuntu dropped PostgreSQL 16'
assert_lacks scripts/ubuntu.sh '/etc/postgresql/16/'                 'ubuntu has no PostgreSQL 16 paths'
# PGDG's libgdal39 needs libmariadb3 -> mariadb-common, which 26.04's mysql-server
# Conflicts with: apt silently removes MySQL and autoremove deletes the rest.
assert_has   scripts/ubuntu.sh '/etc/apt/preferences.d/settler-postgis' 'ubuntu pins PostGIS/GDAL away from PGDG'
assert_has   scripts/ubuntu.sh 'Pin: origin apt.postgresql.org'          'ubuntu pins by PGDG origin'
pin_line=$(grep -n 'preferences.d/settler-postgis' scripts/ubuntu.sh | head -1 | cut -d: -f1)
pg_line=$(grep -n 'apt-get install -y postgresql-18 ' scripts/ubuntu.sh | head -1 | cut -d: -f1)
if [ -n "$pin_line" ] && [ -n "$pg_line" ] && [ "$pin_line" -lt "$pg_line" ]; then ok "the PostGIS pin is written before PostgreSQL is installed"; else bad "the PostGIS pin is written before PostgreSQL is installed"; fi
# MySQL 8.4 removed default_authentication_plugin; the server refuses to start with it.
assert_lacks scripts/ubuntu.sh 'default_authentication_plugin'       'ubuntu does not set the removed default_authentication_plugin'
assert_has   scripts/ubuntu.sh 'mysql_native_password = ON'          'ubuntu loads mysql_native_password for MySQL 8.4'
# SET GLOBAL time_zone is lost on the next restart; it must live in the config.
assert_has   scripts/ubuntu.sh "default-time-zone = '+00:00'"        'ubuntu persists the MySQL UTC timezone in config'

echo "== php 8.5 list has no duplicates =="
dupes=$(php85_pkgs scripts/ubuntu.sh | sort | uniq -d)
if [ -z "$dupes" ]; then ok "ubuntu.sh php8.5 list is duplicate-free"; else bad "ubuntu.sh php8.5 list repeats: $(echo "$dupes" | tr '\n' ' ')"; fi

echo "== bug fixes (all scripts) =="
for f in scripts/*.sh; do
  assert_has   "$f" 'apt-get install -y ngrok' "$f installs ngrok non-interactively"
  assert_lacks "$f" 'apt-get install ngrok'    "$f has no bare 'apt-get install ngrok'"
  assert_lacks "$f" '| xargs apt-get -y purge' "$f guards xargs against empty input"
  assert_has   "$f" '| xargs -r apt-get -y purge' "$f uses xargs -r"
done

echo "== php 8.6 list has no duplicates =="
dupes=$(sed -n '/^  # PHP 8\.6$/,/^$/p' scripts/ubuntu.sh | grep -oE 'php8\.6[a-z0-9.-]*' | sort | uniq -d)
if [ -z "$dupes" ]; then ok "ubuntu.sh php8.6 list is duplicate-free"; else bad "ubuntu.sh php8.6 list repeats: $(echo "$dupes" | tr '\n' ' ')"; fi

echo "== ubuntu.sh targets 26.04 =="
# Ubuntu 26.04 dropped libpcre3 entirely.
assert_has   scripts/ubuntu.sh 'libpcre2-dev'      'ubuntu uses libpcre2-dev'
assert_lacks scripts/ubuntu.sh 'libpcre3-dev'      'ubuntu does not install libpcre3-dev (gone in 26.04)'
assert_has   scripts/ubuntu.sh 'omit_dracutmodules+=" net-lib systemd-networkd dyn-netconf "' 'ubuntu keeps networking out of the dracut initrd'
assert_has   scripts/ubuntu.sh "s/ ?ds=nocloud-net" 'ubuntu strips installer boot args from GRUB'

echo "== deleted build data is released from the disk =="
# bento's zero-fill doesn't run on qemu, so only TRIM keeps the libvirt box small.
assert_has   scripts/ubuntu.sh 'fstrim -av' 'ubuntu trims the disk at the end of the build'

echo
if [ "$fail" -eq 0 ]; then echo "ALL CHECKS PASSED"; else echo "SOME CHECKS FAILED"; fi
exit "$fail"
