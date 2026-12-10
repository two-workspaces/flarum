# Flarum 2 from crazy-max's image (Alpine, nginx + PHP-FPM 8.5 under s6-overlay).
# Flarum ships no official image; this one is the maintained one and is
# version-tagged per Flarum core release. Bump the tag to upgrade: migrations
# run on boot.
FROM crazymax/flarum:2.0.2

# 1. The first install uses our generated admin instead of the image's
#    flarum/flarum, and starts with mail going to the log (the stock "mail"
#    driver needs a sendmail binary that isn't there).
# 2. After every boot's migrate, apply FLARUM_ALLOW_SIGNUP (railway-after-config.sh).
# 3. The scheduler runs inside this container (crond), not as a sidecar service.
COPY railway-entrypoint.sh /usr/local/bin/railway-entrypoint.sh
COPY railway-after-config.sh /usr/local/share/railway/after-config.sh
COPY notice.php /usr/local/share/railway/notice.php
RUN set -eux; \
  cfg=/etc/s6-overlay/scripts/config; \
  sed -i \
    -e "s|^  username: flarum$|  username: '\${RW_ADMIN_USERNAME_Q}'|" \
    -e "s|^  password: flarum$|  password: '\${RW_ADMIN_PASSWORD_Q}'|" \
    -e "s|^  password_confirmation: flarum$|  password_confirmation: '\${RW_ADMIN_PASSWORD_Q}'|" \
    -e "s|^  email: flarum@flarum.docker$|  email: '\${RW_ADMIN_EMAIL_Q}'|" \
    -e "s|^  forum_title: \${FLARUM_FORUM_TITLE}$|  forum_title: '\${RW_FORUM_TITLE_Q}'\n  mail_driver: log\n  mail_from: '\${RW_ADMIN_EMAIL_Q}'|" \
    -e '/default credentials (flarum\/flarum)/d' \
    -e '/and change them!/d' \
    "$cfg"; \
  grep -q "RW_ADMIN_PASSWORD_Q" "$cfg"; grep -q "mail_driver: log" "$cfg"; \
  ! grep -q "password: flarum" "$cfg"; \
  echo '. /usr/local/share/railway/after-config.sh' >> "$cfg"; \
  sed -i 's|^if \[ "\$SIDECAR_CRON" != "1" \]; then$|if false; then|' /etc/s6-overlay/scripts/config-cron; \
  grep -q '^if false; then' /etc/s6-overlay/scripts/config-cron; \
  sed -i 's|^  rm -f "\${contents}/cron"$|  touch "${contents}/cron"|' /etc/s6-overlay/scripts/runtime-bundles; \
  grep -q 'touch "${contents}/cron"' /etc/s6-overlay/scripts/runtime-bundles; \
  chmod 755 /usr/local/bin/railway-entrypoint.sh

# nginx "auto" starts one worker per host CPU (dozens on Railway) and hits the
# process limit: fork() failed, log flood. Two are plenty behind Railway's edge.
ENV PORT=8000 \
  NGINX_WORKER_PROCESSES=2
EXPOSE 8000
ENTRYPOINT ["/usr/local/bin/railway-entrypoint.sh"]
