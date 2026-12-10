# Deploy and Host Flarum on Railway

[![Deploy on Railway](https://railway.com/button.svg)](https://railway.com/new/template/flarum-server?referralCode=sLjDXb&utm_medium=integration&utm_source=button&utm_campaign=flarum-server)

[Flarum](https://github.com/flarum/flarum) is a fast, simple forum for online communities: discussions sorted by activity, tags instead of sub-forums, mentions, likes, notifications and a mobile-friendly single-page interface, with an extension system for everything else. This template runs Flarum 2 with a private MariaDB, the admin account created before the forum goes public, and no open installer.

## About Hosting Flarum

The stack is two services: Flarum (nginx and PHP-FPM 8.5, from the maintained `crazymax/flarum` image) and a private MariaDB.

- **Installed before it goes public.** A fresh Flarum shows its installer to whoever opens the URL first, and the image this builds on installs itself with the login `flarum` / `flarum`. This template installs Flarum on the first boot with the username `admin` and a generated password instead, before the web server starts. MariaDB has a generated password and no public proxy.
- **Sign-up closed until you open it.** A new forum has no mail set up, so people who sign up could never confirm their address. Set `FLARUM_ALLOW_SIGNUP=true` once mail works (see below). The variable is applied on every boot and wins over the switch in the admin panel.
- **Data on a volume.** Uploaded avatars and logos, compiled assets, logs and the list of installed extensions live on `/data`. Extensions you add in the admin panel's extension manager are reinstalled from that list on every boot, so they survive redeploys and upgrades. Migrations run on every boot.
- **Scheduler included.** Flarum's scheduled tasks run inside the same container every minute; no extra service.
- **A page instead of a crash loop.** A wrong variable or an unreachable database shows a page saying what to fix, and the deploy stays up.

## Common Use Cases

- A community forum for a product, open-source project or game
- A support and Q&A board next to your docs
- A private discussion space for a club, class or team

## Dependencies for Flarum Hosting

- MariaDB 11.8 LTS (included, private network only)

### Deployment Dependencies

- [Flarum documentation](https://docs.flarum.org/)
- [Flarum extensions (Extiverse)](https://extiverse.com/)
- [crazymax/flarum image](https://github.com/crazy-max/docker-flarum)
- [Template source on GitHub](https://github.com/two-workspaces/flarum)

### Implementation Details

**Sign in** at your Railway domain with the username `admin` and the `FLARUM_ADMIN_PASSWORD` value from the Flarum service's Variables tab. The admin panel is at `/admin`. Change the password and the email (`admin@example.com` by default) under Settings; both variables are read on the first boot only.

**Email.** Flarum needs mail for sign-up confirmations, password resets and notifications. It starts with the `log` driver, which writes mail to `storage/logs` on the volume instead of sending it. Railway allows outbound SMTP only on the Pro plan; on any plan, pick **Mailgun** or **Postmark** under Admin → Email, which send over HTTPS. Then set `FLARUM_ALLOW_SIGNUP=true` and redeploy.

**Custom domain.** After adding one on Railway, set `FLARUM_BASE_URL` to `https://your.domain` and redeploy; Flarum builds every link from it.

**Memory.** Idle, Flarum uses about 100 MB and MariaDB about 170 MB; under steady load (20 concurrent readers) Flarum stayed near 260 MB and MariaDB near 210 MB, so both fit the Free plan's 512 MB per service. The PHP worker pool is sized to the service's memory limit. Installing extensions runs Composer, which needs more; raise the Flarum service's memory for that if it fails.

**Upgrades.** Each release of this template pins a Flarum version; a redeploy on a newer one runs the migrations by itself.

## Why Deploy Flarum on Railway?

Railway runs the forum and its database together, with private networking between them, TLS on the public domain, and a volume for each. You skip the installer race and the default login, and you pay for what the forum uses.
