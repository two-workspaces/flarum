#!/bin/bash
# Railway wrapper for crazymax/flarum: checks the variables and the database before
# handing over to s6 (/init). The image's own config script exits on a bad setting,
# and s6 then stops the container, so Railway would restart it in a loop; here every
# problem we can see up front becomes a page that says what to fix instead.
set -u

notice() {
  echo "Flarum: $1" >&2
  export RAILWAY_NOTICE="$1"
  exec gosu flarum:flarum php -S "0.0.0.0:${PORT:-8000}" /usr/local/share/railway/notice.php
}

# Memory: PHP-FPM workers plus nginx and crond; under this the first install is
# OOM-killed (Railway Free plan services get 512 MB, which is enough).
MIN_MB=200
if [ -r /sys/fs/cgroup/memory.max ]; then
  max=$(cat /sys/fs/cgroup/memory.max)
  if [ "$max" != max ] && [ "$max" -lt $((MIN_MB * 1024 * 1024)) ]; then
    notice "This service has $((max / 1024 / 1024)) MB of memory; Flarum needs at least $MIN_MB MB. Raise it in Settings > Resources."
  fi
fi

[ "${PORT:-8000}" = 8000 ] || notice "PORT must be 8000 (nginx in this image listens there); got \"${PORT}\"."

if [ -z "${FLARUM_BASE_URL:-}" ] && [ -n "${RAILWAY_PUBLIC_DOMAIN:-}" ]; then
  export FLARUM_BASE_URL="https://${RAILWAY_PUBLIC_DOMAIN}"
fi
FLARUM_BASE_URL="${FLARUM_BASE_URL%/}"; export FLARUM_BASE_URL
case "${FLARUM_BASE_URL:-}" in
  http://?*|https://?*) ;;
  *) notice "FLARUM_BASE_URL must be the forum's public address, e.g. https://\${{RAILWAY_PUBLIC_DOMAIN}} (got \"${FLARUM_BASE_URL:-}\"). If it is empty, generate a domain under Settings > Networking first." ;;
esac
case "${FLARUM_BASE_URL}" in *"'"*|*" "*) notice "FLARUM_BASE_URL must not contain quotes or spaces." ;; esac
case "${FLARUM_DEBUG:-false}" in true|false) ;; *) notice "FLARUM_DEBUG must be true or false (got \"${FLARUM_DEBUG}\")." ;; esac
case "${FLARUM_ALLOW_SIGNUP:-false}" in true|false|1|0|yes|no|on|off) ;; *) notice "FLARUM_ALLOW_SIGNUP must be true or false (got \"${FLARUM_ALLOW_SIGNUP}\")." ;; esac
for v in DB_HOST DB_NAME DB_USER DB_PASSWORD; do
  [ -n "${!v:-}" ] || notice "$v is empty. It is wired to the MariaDB service by reference; restore it from the template (\${{MariaDB.…}})."
done
case "${DB_PASSWORD}" in *"'"*|*"\\"*) notice "DB_PASSWORD must not contain quotes or backslashes (it is written into Flarum's config.php)." ;; esac

# Database: wait for MariaDB (it can take ~20 s on a first boot).
db() { mariadb -h "$DB_HOST" -P "${DB_PORT:-3306}" -u "$DB_USER" "-p${DB_PASSWORD}" "$@"; }
wait_s=${DB_WAIT_SEC:-180}; t=0; err=""
until err=$(db -e 'SELECT 1' 2>&1 >/dev/null); do
  case "$err" in
    *"Access denied"*) notice "MariaDB refused the login for user \"$DB_USER\": DB_USER or DB_PASSWORD doesn't match the MariaDB service. Restore them from the template (\${{MariaDB.MARIADB_USER}}, \${{MariaDB.MARIADB_PASSWORD}})." ;;
    *"Unknown database"*) notice "MariaDB has no database \"$DB_NAME\". Restore DB_NAME from the template (\${{MariaDB.MARIADB_DATABASE}})." ;;
  esac
  t=$((t + 3))
  if [ "$t" -ge "$wait_s" ]; then
    # Serve the reason, keep trying, and start Flarum as soon as MariaDB answers.
    reason="Can't reach MariaDB at ${DB_HOST}:${DB_PORT:-3306} after ${wait_s} s (${err##*ERROR }). Check that the MariaDB service is running; this page retries every 15 s and starts Flarum by itself when it answers."
    echo "Flarum: $reason" >&2
    RAILWAY_NOTICE="$reason" gosu flarum:flarum php -S "0.0.0.0:${PORT:-8000}" /usr/local/share/railway/notice.php &
    srv=$!
    trap 'kill $srv 2>/dev/null; exit 0' TERM INT
    until db -e 'SELECT 1' >/dev/null 2>&1; do sleep 15 & wait $!; done
    kill "$srv"; wait "$srv" 2>/dev/null
    trap - TERM INT
    echo "Flarum: MariaDB answers now, starting." >&2
    break
  fi
  sleep 3
done
db -e "SELECT 1" "$DB_NAME" >/dev/null 2>&1 || notice "MariaDB has no database \"$DB_NAME\" (or the user can't use it). Restore DB_NAME from the template."

tables=$(db -Nse 'SHOW TABLES' "$DB_NAME" | wc -l)
if [ "$tables" -eq 0 ]; then
  # First install: the admin comes from these variables (the image's default is flarum/flarum).
  u="${FLARUM_ADMIN_USERNAME:-}"; p="${FLARUM_ADMIN_PASSWORD:-}"; e="${FLARUM_ADMIN_EMAIL:-}"
  [[ "$u" =~ ^[A-Za-z0-9_-]{3,30}$ ]] || notice "FLARUM_ADMIN_USERNAME must be 3-30 letters, digits, - or _ (got \"$u\")."
  [ "${#p}" -ge 8 ] || notice "FLARUM_ADMIN_PASSWORD must be at least 8 characters (Flarum's rule). The template generates one; it is used for the first install only."
  [[ "$e" =~ ^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$ ]] || notice "FLARUM_ADMIN_EMAIL must be an email address (got \"$e\")."
  echo "Flarum: empty database, installing with admin \"$u\"." >&2
fi
# Size the PHP-FPM pool to the memory cap (upstream allows 15 workers, each can reach
# ~40 MB, which a 512 MB service can't hold under load).
mc=15
if [ -r /sys/fs/cgroup/memory.max ] && [ "$(cat /sys/fs/cgroup/memory.max)" != max ]; then
  mc=$(( ($(cat /sys/fs/cgroup/memory.max) / 1048576 - 120) / 40 ))
  [ "$mc" -lt 3 ] && mc=3; [ "$mc" -gt 15 ] && mc=15
fi
sed -i "s/^pm.max_children = .*/pm.max_children = ${FPM_MAX_CHILDREN:-$mc}/" /tpls/etc/php85/php-fpm.d/www.conf
echo "Flarum: PHP-FPM max_children ${FPM_MAX_CHILDREN:-$mc}." >&2

q() { printf '%s' "${1//\'/\'\'}"; }
export RW_ADMIN_USERNAME_Q="$(q "${FLARUM_ADMIN_USERNAME:-admin}")"
export RW_ADMIN_PASSWORD_Q="$(q "${FLARUM_ADMIN_PASSWORD:-}")"
export RW_ADMIN_EMAIL_Q="$(q "${FLARUM_ADMIN_EMAIL:-admin@example.com}")"
export RW_FORUM_TITLE_Q="$(q "${FLARUM_FORUM_TITLE:-Flarum}")"

exec /init
