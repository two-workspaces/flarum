# Sourced at the end of the image's s6 "config" script, after migrate and cache:clear,
# with its variables in scope (dbcmd, DB_NAME, DB_PREFIX). Runs on every boot.
rm -f /tmp/config.yml   # the first install's answers, admin password included

# Sign-up follows FLARUM_ALLOW_SIGNUP on every boot (the variable wins over the admin
# panel's switch). Closed by default: a new forum has no mail set up, so people who
# sign up could never confirm their address.
case "${FLARUM_ALLOW_SIGNUP:-false}" in
  true|1|yes|on) signup=1 ;;
  *) signup=0 ;;
esac
"${dbcmd[@]}" "$DB_NAME" -e "INSERT INTO \`${DB_PREFIX}settings\` (\`key\`, \`value\`) VALUES ('allow_sign_up', '${signup}') ON DUPLICATE KEY UPDATE \`value\` = '${signup}';"
echo "Sign-up is $([ "$signup" = 1 ] && echo open || echo closed) (FLARUM_ALLOW_SIGNUP)."
