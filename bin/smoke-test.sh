#!/usr/bin/env bash
# Smoke-test a built Homestead base box. Run inside the guest:
#   vagrant ssh -c 'bash /vagrant/bin/smoke-test.sh'
#
# A green `packer build` does not mean the provisioning script worked: it runs
# without `set -e`, so any single command can fail silently. This is what
# actually proves the box.
set -uo pipefail

fail=0
ok()  { printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1"; fail=1; }

check() {  # check DESCRIPTION COMMAND...
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then ok "$desc"; else bad "$desc"; fi
}

# shellcheck disable=SC1091
. /etc/os-release
echo "== $PRETTY_NAME on $(arch) =="

warns=0
warn_check() {  # like check, but a miss is reported without failing the run
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then ok "$desc"; else printf '  WARN  %s\n' "$desc"; warns=1; fi
}

DEFAULT_PHP=8.6
PHP_VERSIONS="5.6 7.0 7.1 7.2 7.3 7.4 8.0 8.1 8.2 8.3 8.4 8.5 8.6"

# Installer boot args must not ship, and the initrd must not take its own DHCP
# lease (Vagrant on Parallels would then connect to a stale IP).
check "kernel cmdline has no installer args" bash -c '! grep -q -E "autoinstall|ds=nocloud" /proc/cmdline'
if [ -d /usr/lib/dracut/modules.d ]; then
  check "initrd has no networking" bash -c '! sudo lsinitrd "/boot/initrd.img-$(uname -r)" | grep -q systemd-networkd'
fi

check "php $DEFAULT_PHP is the default" bash -c "php -v | head -1 | grep -q 'PHP $DEFAULT_PHP'"
check "php$DEFAULT_PHP-fpm is enabled"  systemctl is-enabled "php$DEFAULT_PHP-fpm"
# xdebug is deliberately disabled on the CLI (phpdismod -s cli), so probe FPM.
for ext in pgsql xdebug pdo_mysql imagick redis memcached; do
  check "php8.5 has $ext"           bash -c "php-fpm8.5 -m | grep -qix $ext"
done
# xdebug/imagick/redis/memcached come from Sury, or are built with PIE.
for ext in pgsql pdo_mysql pdo_pgsql xdebug imagick redis memcached; do
  check "php8.6 has $ext"           bash -c "php-fpm8.6 -m | grep -qix $ext"
done
check "php8.6 xdebug ini has Homestead config" grep -q 'xdebug.client_port = 9003' /etc/php/8.6/mods-available/xdebug.ini
check "php8.6 xdebug is off on the CLI" bash -c "! php8.6 -m | grep -qix xdebug"
# No release of these builds on 8.6.0 yet (Sury, PIE or pecl). Rebuild once
# one does to clear the warnings.
for ext in imap pspell xmlrpc; do
  warn_check "php8.6 has $ext"      bash -c "php-fpm8.6 -m | grep -qix $ext"
done
for v in $PHP_VERSIONS; do
  check "php$v is installed"        bash -c "php$v -v >/dev/null"
done

# Regression test for the missing -y on 'apt-get install ngrok'.
check "ngrok is installed"          ngrok version

check "database service is up"      systemctl is-active mysql
check "database accepts homestead"  bash -c 'mysql -h 127.0.0.1 -uhomestead -psecret -e "select 1" >/dev/null'
check "homestead database exists"   bash -c 'mysql -h 127.0.0.1 -uhomestead -psecret -e "use homestead" >/dev/null'
check "database timezone is UTC"    bash -c 'mysql -h 127.0.0.1 -uhomestead -psecret -N -e "select @@global.time_zone" | grep -q "+00:00"'

# Provisioning ends with 'systemctl disable postgresql' to lower boot overhead,
# so it is installed-but-stopped on a fresh boot. Start it before asserting.
check "postgres starts"             sudo systemctl start postgresql
check "postgres responds"           bash -c 'sudo -u postgres psql -c "select 1" >/dev/null'
check "postgres is 18"              bash -c 'sudo -u postgres psql -tAc "show server_version" | grep -q "^18\."'
# PGDG's GDAL pulls libmariadb3, which makes apt remove mysql-server on 26.04
# (and autoremove the client). "service is active" alone did not catch that.
check "mysql-server is installed"   bash -c 'dpkg-query -W -f="\${Status}" mysql-server | grep -q "install ok installed"'
check "mysql client is installed"   command -v mysql
check "libmariadb3 is not installed" bash -c '! dpkg-query -W -f="\${Status}" libmariadb3 2>/dev/null | grep -q "install ok installed"'
# Use a throwaway database: Homestead's postgresql feature re-creates the
# cluster, so the box's own 'homestead' database may not exist.
check "postgis extension loads"     bash -c 'sudo -u postgres dropdb --if-exists smoke_postgis; sudo -u postgres createdb smoke_postgis && sudo -u postgres psql -d smoke_postgis -tAc "create extension postgis; select postgis_version()" | grep -q .; r=$?; sudo -u postgres dropdb smoke_postgis; exit $r'
check "mysql is 8.4 LTS"            bash -c 'mysql -h 127.0.0.1 -uhomestead -psecret -N -e "select version()" | grep -q "^8\.4\."'
# PHP < 7.4 cannot speak caching_sha2_password; the homestead user must stay native.
check "homestead uses native auth"  bash -c 'mysql -h 127.0.0.1 -uhomestead -psecret -N -e "select plugin from mysql.user where user=\"homestead\" and host=\"%\"" | grep -qx mysql_native_password'
check "php7.3 can reach mysql"      bash -c 'php7.3 -r "new PDO(\"mysql:host=127.0.0.1;dbname=homestead\",\"homestead\",\"secret\");"'

check "redis responds"              bash -c 'redis-cli ping | grep -q PONG'
check "memcached is listening"      bash -c 'systemctl is-active memcached'
# beanstalkd is installed and its /etc/default START flag is set, but the unit
# is never explicitly enabled, so only assert the binary is present.
check "beanstalkd is installed"     command -v beanstalkd
check "mailpit is running"          bash -c 'systemctl is-active mailpit'
check "supervisor is running"       bash -c 'systemctl is-active supervisor'

check "node is installed"           node -v
check "node is 26 LTS"              bash -c 'node -v | grep -q "^v26\."'
check "go is installed"             bash -c 'PATH=/usr/local/go/bin:$PATH go version'
check "docker is installed"         docker --version
check "composer is installed"       /usr/local/bin/composer --version

echo
if [ "$fail" -eq 0 ]; then echo "ALL CHECKS PASSED"; else echo "SOME CHECKS FAILED"; fi
[ "$warns" -eq 0 ] || echo "(with warnings: see WARN lines above)"
exit "$fail"
