# Changelog

All notable changes to **StacksteadPress** are listed here. It follows [Semantic Versioning](https://semver.org/).

StacksteadPress started from **DokployPress** 3.3.0 (formerly KSM WPDokploystack, based on [itsmereal/dokploy-wp](https://github.com/itsmereal/dokploy-wp) by [Al-Mamun Talukder](https://itsmereal.com)). DokployPress's own history is kept below 1.0.0.

---

## [1.2.2] - 19/12/2026

### Fixed
- **A site imported with a plugin shows at once, not the fresh install** (#19). Migrate Guru and other plugin migrators write the database directly, so the Redis object cache and MilliCache kept the fresh install's settings and pages, and the site went on showing "Hello world!" and the default theme. The site now keeps a mark in its database and notices, within a minute, when the database was replaced under it: it clears the object cache and MilliCache's pages, and the next visit runs the full post-import clean-up. The clean-up now clears MilliCache's pages too, which it missed. It costs one small query at most every 30 seconds.
- The smoke test publishes its port on 127.0.0.1 only.

## [1.2.1] - 18/12/2026

### Fixed
- **An update no longer fails its health check while the site's links move.** Since 1.2.0 the site moves its links to Stackstead's address at each start, with `wp search-replace` over every table. On a big site that took longer than the 5 minutes Stackstead's health check waits. The new copy was stopped before it served, the move was cut short, and the next try met the same fate, so the update could never go live. The move now runs in the background while the site serves. A move cut short is safe to run again, and the next start finishes it.

## [1.2.0] - 10/12/2026

### Changed
- **The site address follows the domain.** A site starts on Stackstead's temporary address (`name.1-2-3-4.sslip.io`), and WordPress saves it as its own (`home`, `siteurl`). When the site got its domain, Stackstead's `PUBLIC_URL` moved, but WordPress kept the old address. wp-admin then sent every sign-in to an address that no longer served the site, so nobody could log in. At each start the site now moves to `PUBLIC_URL` (or `WORDPRESS_PUBLIC_URL`) from an internal address, from Stackstead's temporary address, or from the address it set last, and moves the links in the site's content with it, including the JSON-escaped ones page builders keep (`wp search-replace`; `guid` is left alone). If the links can't be moved, the address stays and the next start tries again. An address you set yourself stays, and a multisite network is left to you.

## [1.1.3] - 10/12/2026

### Fixed
- **Every request is in the `web` log.** The web server wrote only its start-up lines and PHP errors, so a page that failed, an upload cut short or a wp-admin action left no trace in Stackstead's **Logs**. It now writes one JSON line per request: method, address, answer, size and how long it took. Cookies and the `Authorization` header are written as `REDACTED`; the health check is left out.

## [1.1.2] - 08/12/2026

### Fixed
- **A site added with Add app reaches its managed MariaDB.** Stackstead gives the linked parts `MYSQL_HOST`, `MYSQL_USER`, `MYSQL_PASSWORD` and `MYSQL_DATABASE`, but not WordPress's own `WORDPRESS_DB_*` for an image not named `wordpress` (Stackstead#1618), so the site showed "Error establishing a database connection". When `WORDPRESS_DB_HOST` is not set, the image now takes them from `MYSQL_*`: in every part, and in `wp` in the Terminal. A MariaDB run as a plain part sets `WORDPRESS_DB_*` itself, and nothing changes.
- **Memory limits measured, not inherited.** The old ones came from DokployPress: `web` 2 GB, `mariadb` 1.5 GB, `redis` 768 MB, `worker` 512 MB, about 4.8 GB a site. A site with 200 posts uses about 300 MB in all (`web` 110 to 180 MB under load). The new limits are `web` 512 MB, `mariadb` 384 MB (buffer pool 96M), `redis` 128 MB (maxmemory 96mb), `worker` 256 MB, about 1.25 GB a site. They ran under the same load (1,200 cached pages and 20 uncached searches at once) with nothing stopped and no slower. `PHP_MEMORY_LIMIT` defaults to `256M` (was `384M`), so two heavy requests at once still fit in `web`. Sites already made keep their limits until you change them under **Resources & copies**; a shop or a busy site: `web` 768 MB to 1 GB and `mariadb` 768 MB.
- **ImageMagick's memory is capped** (`MAGICK_MEMORY_LIMIT=96MiB`, `MAGICK_MAP_LIMIT=192MiB`, `MAGICK_THREAD_LIMIT=1`): above it, it works on disk. Measured: two 24-megapixel photos imported at once in a 512 MB `web` stopped one of them; with the caps both imported in 14 seconds, under search traffic, with nothing stopped.
- **A database on another port** (`WORDPRESS_DB_HOST` as `host:port`) is reached by the start-up check and the dump, which took the whole value as a host name.
- **The cache plugins are turned on only once WordPress is set up and its database answers.** Before, a first visit with no database, or the setup screens, ended in a fatal error (`in_array()`).

## [1.1.1] - 08/12/2026

### Changed
- **`compose.yml` is at the top of the repository** (it was `stackstead/compose.yml`). Stackstead's **Add app** reads a Compose file only there: it then makes the four parts, with `mariadb` and `redis` as managed databases, running the image GitHub publishes. Before, it found only `wordpress/Dockerfile` and made one part to build on the server.
- **The README's steps are Add app, GitHub, this repository** (or your fork), in place of **New project**, which Stackstead's dashboard no longer has.

The image is built from the same code as 1.1.0, published as `:1.1.1`.

## [1.1.0] - 08/12/2026

Stackstead now does what 1.0 worked around (stacksteadpress#1). Needs Stackstead **1.11.0** or later.

### Changed
- **MariaDB is a database Stackstead manages.** At import, choose **Managed database** for `mariadb`. Stackstead then:
  - runs MariaDB 11.8 and backs it up every night as a dump;
  - tests that the backups restore;
  - gives `web` and `worker` their own database user.
  Restores take the Stackstead way: a test copy, then **Apply**, with **Undo**. Kept **As an app**, `mariadb` still works, and Stackstead dumps it before copying its files.
- **The `mariadb-dump` part is gone** from the Compose file. Stackstead backs MariaDB up itself. Its script stays in the image for sites made with 1.0, until they remove the part.
- **The worker is a scheduled part.** It runs one round of WP-Cron and Action Scheduler every minute (`stacksteadpress-worker --once`), so each run shows in Stackstead's **Scheduled runs**, and a failed or missed run raises an alert. A round that cannot reach the database fails (exit 1) instead of passing quietly. Without `--once` it still loops, for `docker compose`. `WORKER_INTERVAL` only applies to that loop.
- **MariaDB as an app has a plain command.** The `sh -c` entrypoint is gone: Stackstead fills in `${DB_INNODB_BUFFER_POOL_SIZE:-256M}` itself.

### Moving a site made with 1.0
See [docs/guide.md](docs/guide.md#update-a-site-made-with-10). In short:
- **Now:** **Import a Compose file again** with this version, then deploy the group `wordpress` on `1.1.0`. The worker becomes scheduled, and `mariadb-dump` keeps running.
- **Later:** once Stackstead has its **Make it a managed database** button (Stackstead #1567), convert `mariadb`, then delete `mariadb-dump`.

---

## [1.0.1] - 06/12/2026

### Added
- `WORDPRESS_ALLOW_XMLRPC` (default `false`). `xmlrpc.php` stays closed unless it is `true`: Jetpack needs it open, because WordPress.com reaches the site through it. DokployPress closed it with no way to open it.

### Fixed
- `/.well-known/` is served. The rule against hidden files also closed it, which stops plugins that answer domain checks there, such as Apple Pay's for WooCommerce Stripe. Other hidden files (`.env`, `.git`, `.htaccess`) still answer 403.

---

## [1.0.0] - 06/12/2026

The DokployPress stack, changed to run on [Stackstead](https://github.com/Krafty-Sprouts-Media-LLC/Stackstead) instead of Dokploy.

### Changed
- **One image, `ghcr.io/krafty-sprouts-media-llc/stacksteadpress`, on FrankenPHP.** PHP runs inside Caddy as one process that answers HTTP itself, so the `nginx` container is gone, and with it the `NGINX_*` settings and the rule that `NGINX_FASTCGI_TIMEOUT` must equal `PHP_MAX_EXECUTION_TIME`. Stackstead's proxy does HTTPS, compression and the security headers. DokployPress's Nginx rules (blocked paths, multisite rewrites, long cache for static files) are in `wordpress/Caddyfile`.
- **Everything runs as `www-data`**, the web server included; no PHP request runs as root.
- **`PHP_FPM_*` settings are replaced by `PHP_THREADS`** (default 6): how many PHP requests run at once.
- **Install by importing `stackstead/compose.yml`** in Stackstead (Import Compose file). The Dokploy template, `template.toml`, `meta.json` template fields and `blueprints/` are gone.
- **One database password, `DB_PASSWORD`**, used by MariaDB and WordPress; `DB_ROOT_PASSWORD` for MariaDB's root. Stackstead makes both on import. `MYSQL_PASSWORD`, `MYSQL_ROOT_PASSWORD` and `WORDPRESS_DB_PASSWORD` are no longer set by hand.
- **Parts are named by role:** `web`, `worker`, `mariadb`, `mariadb-dump`, `redis` (DokployPress: `wordpress`, `nginx`, `db`, ...). `WORDPRESS_DB_HOST` is `mariadb`; a migrated `wp-config.php` that names `db` is corrected at start.
- **The cache constants live in a block of `wp-config.php`** that loads `stacksteadpress-config.php` from the image, instead of `WORDPRESS_CONFIG_EXTRA`. Redis is read from `REDIS_URL` when Stackstead manages it (with its password), or is the `redis` part with no password.
- **The site address follows Stackstead's `PUBLIC_URL`**; `WORDPRESS_PUBLIC_URL` only overrides it.
- **WP-Cron and Action Scheduler run in one `worker` part**, every 60 seconds (`WORKER_INTERVAL`), from WP-CLI. DokployPress ran WP-Cron every 5 minutes over HTTP in a separate container. `WP_CRON_INTERVAL` and `ACTION_SCHEDULER_INTERVAL` are replaced by `WORKER_INTERVAL`; `ACTION_SCHEDULER_RUNNER=disabled` still turns the queue off.
- **The cache plugins are in the image** and copied into a site that lacks them; the `plugin-installer` container is gone.
- **Memory limits are part settings in Stackstead** (Resources & copies), not `*_MEMORY_LIMIT` variables. The defaults are the same.
- The mu-plugins are renamed `stacksteadpress-*`; the old `dokploypress-*` and `ksm-*` files are removed at start, and DokployPress's migration marker is carried over.

### Added
- **`mariadb-dump`: a nightly dump of the database** (02:30 UTC, `DB_DUMP_AT`; newest 3 kept, `DB_DUMP_KEEP`) into its own volume, which Stackstead backs up. Stackstead copies MariaDB's data folder while it runs, and such a copy may not restore; the dump does. `stacksteadpress-db-dump --now` makes one on demand.
- The web part waits up to 2 minutes (`DB_WAIT_SECONDS`) for the database at start: Stackstead starts all parts together.
- `tests/static-checks.sh`: checks, without Docker, that the Compose file holds nothing Stackstead's import refuses or runs differently.
- The smoke test now proves a MilliCache page cache hit, the blocked paths, WP-Cron through the worker, and a complete dump. No image is published unless it passes.

### Removed
- phpMyAdmin and SFTP (the `tools` profile). Stackstead's Files tab browses, edits, uploads and downloads the site's files; see `docs/guide.md` for the database.
- The one-time MariaDB 10.6 snapshot (`db-preupgrade-snapshot`); new sites start on 11.8.
- `STACK_SLUG`: Stackstead names each environment's volumes itself.
- The legacy `/blogs.dir` alias for pre-3.5 multisite installs.

---

# DokployPress history

## [3.3.0] - 19/11/2026

### Fixed
- `blueprints/dokploypress/docker-compose.yml` — **`WORDPRESS_MEMORY_LIMIT`, `DB_MEMORY_LIMIT` and `REDIS_MEMORY_LIMIT` did nothing on GitHub-linked sites.** The README documents them, and the root `docker-compose.yml` uses them, but the blueprint that GitHub-linked sites deploy never referenced them, so `wordpress`, `db` and `redis` ran with no memory limit at all. On a 32 GB server with about 20 sites, an unbounded Redis grew to 2.8 GB and the kernel's out-of-memory killer killed it about 20 times in two days, every two minutes in each burst, stalling every app on the server. The three services now get `deploy.resources.limits.memory` (the pattern `action-scheduler` already used and that `docker stats` confirms is applied): `WORDPRESS_MEMORY_LIMIT` (default `2G`), `DB_MEMORY_LIMIT` (default `1.5G`) and `REDIS_MEMORY_LIMIT` (default `1280M`). A container that reaches its limit is restarted on its own; the server and the other sites keep running.
- `docker-compose.yml`, `blueprints/dokploypress/docker-compose.yml` — **Redis no longer saves to disk** (`--save ""`, `--appendonly no`, and the `redis_data` volume is no longer mounted). Each restart used to reload the whole saved cache from disk before serving; after an out-of-memory kill that meant reading gigabytes back in, stalling the server again, filling up and being killed again. It is an object and page cache, so starting empty is correct. The old `<slug>_redis_data` volume is left in place and can be deleted.
- `wordpress/docker-entrypoint-custom.sh` — **A PHP-FPM worker setting out of order no longer takes the whole stack down.** `PHP_FPM_MAX_CHILDREN=10` with `PHP_FPM_MAX_SPARE_SERVERS=14` made PHP-FPM refuse to start (exit 78), and every service waiting on `wordpress` being healthy stayed down with it. The entrypoint now corrects the values into `min_spare ≤ start ≤ max_spare ≤ max_children`, replaces anything that isn't a positive whole number with the default, and logs a ⚠️ line for each correction. The startup log now shows all four effective values.

- `wordpress/dokploypress-cache-bootstrap.php` (1.2.0) — **The cache bootstrap mu-plugin no longer starts WP-CLI on every request.** It ran `wp redis enable` and `wp millicache drop` through `exec()` on every uncached page load, and each call boots a second, complete WordPress, roughly tripling the PHP work per request. It now runs a command only when its drop-in is missing (`wp-content/object-cache.php` for Redis Object Cache, `wp-content/advanced-cache.php` for MilliCache) and the plugin is installed, at most once per 5 minutes per site (transient `dokploypress_cache_bootstrap_lock`). That covers concurrent requests on a fresh site and a command that keeps failing.

### Changed
- `docker-compose.yml` — Defaults raised to match the blueprint: `WORDPRESS_MEMORY_LIMIT` `1G` → `2G`, `DB_MEMORY_LIMIT` `1G` → `1.5G`, `REDIS_MEMORY_LIMIT` `512M` → `1280M`. The old Redis limit equalled `REDIS_MAXMEMORY`, leaving Redis no room above its cache.
- `README.md` — How to size Redis (`used_memory_peak`, hit rate, `evicted_keys`) and why a bigger cache doesn't speed up admin screens; a table of settings that must move together (`REDIS_MAXMEMORY` ↔ `REDIS_MEMORY_LIMIT`, `DB_INNODB_BUFFER_POOL_SIZE` ↔ `DB_MEMORY_LIMIT`, `PHP_FPM_MAX_CHILDREN` ↔ `WORDPRESS_MEMORY_LIMIT`); `redis_data` marked unused in the volume tables (`README.md`, `docs/hosting-guide.md`, `docs/sftp-setup.md`).

### Security
- `docker-compose.yml`, `blueprints/dokploypress/docker-compose.yml` — **WP Admin's plugin and theme file editors are now off by default (`DISALLOW_FILE_EDIT`).** With them on, anyone holding an admin login can paste PHP into any plugin from the dashboard. On inquiral.com, attackers injected a database-dumping backdoor into two plugins' main files on 27 Oct 2026; the editors are one way to do that without server access. Controlled by the new `WORDPRESS_DISALLOW_FILE_EDIT` (default `true`; set `false` to bring the editors back). Installing and updating plugins and themes from the dashboard is unaffected. The constant is set through `WORDPRESS_CONFIG_EXTRA` and skipped if `wp-config.php` already defined it earlier.
- `README.md` — *Dashboard code editor* section documenting `WORDPRESS_DISALLOW_FILE_EDIT`.

### Operator note
- **Before redeploying, check each site's Environment.** A site that raised `REDIS_MAXMEMORY` needs `REDIS_MEMORY_LIMIT` at about 1.5× it (e.g. `1gb` → `1536M`, `1536mb` → `2304M`), or Redis restarts every time its cache fills. A site that raised `DB_INNODB_BUFFER_POOL_SIZE` needs `DB_MEMORY_LIMIT` comfortably above it. A site with a large `PHP_FPM_MAX_CHILDREN` may need `WORDPRESS_MEMORY_LIMIT` above the new `2G` default.
- **GitHub-linked sites**: Redeploy. Data lives in named volumes (`*_data`, `*_db_data`), so recreating containers is safe. Redis comes back empty and refills within minutes. Afterwards **Plugins → Plugin File Editor** and **Appearance → Theme File Editor** are gone from WP Admin.
- **Sites created from the one-click template** keep their own compose file. In the `redis` service, add ` --save "" --appendonly no` to the end of `command:`, remove the `- redis_data:/data` line, and set its memory limit above `REDIS_MAXMEMORY`.
- **Sites created from the one-click template** keep their own compose file: add `defined('DISALLOW_FILE_EDIT') || define('DISALLOW_FILE_EDIT', true);` as the last line of `WORDPRESS_CONFIG_EXTRA` in the `wordpress` service, then redeploy.
- If you already define `DISALLOW_FILE_EDIT` in `WORDPRESS_CONFIG_EXTRA_PERSISTENT`, remove it there; that block loads after `WORDPRESS_CONFIG_EXTRA` and would define the constant a second time.

---

## [3.2.0] - 23/10/2026

### Fixed
- `nginx/default.conf.template` — **502 Bad Gateway on every PHP request after a redeploy that recreated only the `wordpress` container.** Nginx resolved `wordpress` once at startup, so when Compose recreated `wordpress` (any WordPress/PHP/Redis environment change) and it came back on a new IP, Nginx kept sending requests to the old one until Nginx itself was restarted. The Nginx container stayed "healthy" throughout, because `/healthz` never touches PHP. Seen in production on animalofthings.com: `wordpress` "Up 7 minutes", `nginx` "Up 29 hours", site down with 502. The upstream now re-resolves through Docker's embedded DNS (`resolver 127.0.0.11 valid=10s`, `zone`, `server wordpress:9000 resolve` — open-source Nginx 1.27.3+, image is `nginx:1.30-alpine`). Verified: forced a recreated `wordpress` onto a new IP (`.4` → `.6`) without restarting Nginx, and the front page still returned 200. Fixes #11.

### Added
- `docker-compose.yml`, `blueprints/dokploypress/docker-compose.yml` — **New `DB_INNODB_BUFFER_POOL_SIZE` (default `128M`) sets how much memory MariaDB uses to keep data in memory.** The `db` service never set `innodb_buffer_pool_size`, so MariaDB stayed at its built-in 128 MB however large `DB_MEMORY_LIMIT` was. On large sites the posts and postmeta tables don't fit, so MariaDB reads from disk: Media Library searches took over a minute on animalofthings.com (11k articles, 20k media), and uncached pages and every admin screen were slow. The default keeps today's 128 MB, so no site changes unless it opts in. Verified: with `DB_INNODB_BUFFER_POOL_SIZE=256M`, `SELECT @@innodb_buffer_pool_size` reports 256 MB and the full smoke test passes. Fixes #12.
- `README.md` — `DB_INNODB_BUFFER_POOL_SIZE` in *Resource limits* with sizing guidance (about two-thirds of `DB_MEMORY_LIMIT` on a large site), and a troubleshooting entry for slow Media Library search and admin screens.

### Operator note
- **GitHub-linked sites** (compose path `./blueprints/dokploypress/docker-compose.yml`): Redeploy. On large sites, add `DB_INNODB_BUFFER_POOL_SIZE` (e.g. `1G` with `DB_MEMORY_LIMIT=1.5G`) to the Environment tab first.
- **Sites created from the one-click template** keep their own copy of the compose file. Change the three `dokploypress-` image tags to `:3.2.0` for the Nginx fix. For the database setting, also add this line under `image: mariadb:11.8` in the `db` service: `command: --innodb-buffer-pool-size=${DB_INNODB_BUFFER_POOL_SIZE:-128M}`.
- This redeploy recreates `nginx` along with the other services, so it comes up with the fix. After that, recreating `wordpress` alone no longer causes a 502.

---

## [3.1.2] - 21/10/2026

### Security
- `wordpress` image — **Rebuilt on PHP 8.4.27 to fix two critical unauthenticated remote code execution vulnerabilities, CVE-2026-109618 and CVE-2026-109619** ([PHP advisory](https://www.php.net/archive/2026.php#2026-10-21-5)). The 3.1.1 image was built on `wordpress:php8.4-fpm` when it shipped PHP 8.4.25; every PHP 8.4 release before 8.4.27 is affected, and PHP-FPM is listed as at risk. `wordpress/Dockerfile` is unchanged — it already follows `wordpress:php8.4-fpm`, which Docker Hub republished with PHP 8.4.27 on 21 Oct 2026. This release exists to build and publish new image tags on that base. Fixes #9.

### Operator note
**Redeploy every site now.** Restarting a container is not enough — it keeps the PHP inside the old image. After redeploying, `docker exec <wordpress-container> php -v` must report `PHP 8.4.27`.

---

## [3.1.1] - 09/24/2026

### Fixed
- `docker-compose.yml`, `blueprints/dokploypress/docker-compose.yml` — **The `action-scheduler` runner reported a busy queue as a failure every minute.** Action Scheduler lets one runner work at a time (`action_scheduler_queue_runner_concurrent_batches`, default 1); when another runner or a long task holds the batch, `wp action-scheduler run` exits with `Error: There are too many concurrent batches.` The 3.0-era loop treated that as a failure — logging `action-scheduler run failed — will check again` and re-running its `wp cli has-command` check (hence a fresh `Action Scheduler found` line) every interval. Reported from a live site that still had a Dokploy **Schedule** running the same command, so two runners kept blocking each other. The loop now captures the run's output: a busy queue logs `Queue busy — another runner or a long task is working; waiting` once, is retried every interval without re-checking for Action Scheduler, and logs `Queue free again` when a run succeeds; any other error is still printed with the `run failed` line.

### Changed
- `docs/hosting-guide.md` — **Corrected:** the 3.1.0 docs said keeping an old Dokploy Schedule alongside the new container was "harmless, just redundant". Nothing runs twice or is lost, but the two runners block each other, so tasks wait longer. The section now says to delete the schedule, and explains the one-runner-at-a-time rule and the `Queue busy` / `Queue free again` log lines.
- `README.md` — Troubleshooting: what `Queue busy` means and what to check if it never clears.

### Added
- `tests/smoke-test.sh` — Forces a busy queue (a temporary mu-plugin sets the concurrent batch limit to 0) and checks the runner logs `Queue busy` exactly once, never logs `run failed`, and logs `Queue free again` after the limit is lifted.

### Operator note
Redeploy. If you still have a Dokploy **Schedule** running `wp action-scheduler run` for this site, delete it.

---

## [3.1.0] - 09/24/2026

### Added
- `docker-compose.yml`, `blueprints/dokploypress/docker-compose.yml` — **New `action-scheduler` service: runs the Action Scheduler queue from WP-CLI every minute.** Plugins such as WooCommerce and Writura queue their background work with Action Scheduler. Until now it only ran through the `wp-cron` sidecar's `wp-cron.php` web request — every `WP_CRON_INTERVAL` (default 300 s), inside PHP-FPM, so long tasks were cut off at `PHP_MAX_EXECUTION_TIME` / `NGINX_FASTCGI_TIMEOUT`, and sites that needed more had to add a Dokploy Schedule by hand. The new service `extends` `wordpress` (same image, environment, volume and network), replaces the entrypoint with a loop that runs `wp action-scheduler run --quiet` every `ACTION_SCHEDULER_INTERVAL` seconds (default `60`) **as `www-data`** — so files a task creates stay owned by WordPress — with `PHP_MEMORY_LIMIT` passed to WP-CLI directly and no time limit. It never starts PHP-FPM or re-runs the WordPress container's `wp-config.php`/migration fixes, starts only after `wordpress` is healthy, and idles with a single log line until `wp action-scheduler` exists (i.e. a plugin that bundles Action Scheduler is active). New env vars: `ACTION_SCHEDULER_INTERVAL`, `ACTION_SCHEDULER_RUNNER` (`disabled` keeps it idle), `ACTION_SCHEDULER_CPU_LIMIT` (`0.5`), `ACTION_SCHEDULER_MEMORY_LIMIT` (`512M`). The existing `wp-cron` sidecar is unchanged and still handles normal WP-Cron events.
- `tests/smoke-test.sh`, `tests/smoke-test.env` — The smoke test now checks the runner starts as `www-data`, then installs the standalone Action Scheduler plugin, queues an async test action whose hook a temporary mu-plugin handles, and verifies the runner completes it and the callback actually ran (`ACTION_SCHEDULER_INTERVAL=5` in the test env so it doesn't wait a minute). Verified locally: all smoke tests pass, including the two new runner checks. On Windows Git Bash run it with `MSYS2_ARG_CONV_EXCL="/var"` so container paths are not rewritten to Windows paths (not needed on Linux/CI).
- `README.md` — "Action Scheduler runner" row in *What's in the stack*, a *Plugin background queues (Action Scheduler)* settings block, the two new resource-limit variables, and a troubleshooting entry for stuck or timing-out plugin background tasks.
- `docs/hosting-guide.md` — New "Action Scheduler runner — plugin background queues" section: why it exists, how it's built, how to verify it, every setting, and what to do with a Dokploy Schedule added before this release (delete it; leaving it on is harmless but redundant).

### Operator note
Nothing to do: redeploying adds the `action-scheduler` container. If you previously created a Dokploy **Schedule** that runs `wp action-scheduler run` for this site, you can delete it once the container's log shows `Action Scheduler found`.

---

## [3.0.0] - 08/13/2026

> Strict semver: phpMyAdmin moving behind an opt-in profile is a breaking
> change for existing deployments that use it (see below), so this is a
> major bump rather than folding it into a minor release with an operator
> note (the project's other option, per `IMPLEMENTATION_PLAN.md`'s
> "Execution order & versioning" section — considered, not used this time).

### ⚠️ Breaking Change

**phpMyAdmin no longer starts by default.** It moved behind the `tools`
Compose profile (same as SFTP) — it previously ran 24/7 attached to
`dokploy-network` (Traefik-reachable) regardless of whether anyone used it,
which was unnecessary attack surface. **If your existing deployment uses
phpMyAdmin**, add `COMPOSE_PROFILES=tools` in Dokploy's Environment tab
**before** your next Redeploy, or the `phpmyadmin` container will disappear
(SFTP, if you were already using it, is unaffected — it was already
`tools`-gated). See `IMPLEMENTATION_PLAN.md`, Task 3.

### Fixed
- **`wp-config.php` migration auto-fix falsely detected a `DB_HOST` mismatch on every site's first restart, even when nothing had changed** — the detection regex `grep -oP "(?<=DB_HOST', ')[^']+"` in `wordpress/docker-entrypoint-custom.sh` matched its lookbehind as a bare substring inside the base image's pristine, unmodified line `define( 'DB_HOST', getenv_docker('WORDPRESS_DB_HOST', 'mysql') );` — specifically inside `'WORDPRESS_DB_HOST', 'mysql'`, since nothing required a quote character directly before `DB_HOST`. This spuriously captured `mysql` (the `getenv_docker()` fallback default, never the live value) as the "current" `DB_HOST`, which never matched the expected `db`, triggering the migration auto-fix path on every site's very first restart/redeploy — before `wp-config.php`'s `DB_HOST` line had ever actually been converted to a literal value. Reproduced directly: brought up a fresh stack, confirmed `wp config get DB_HOST` correctly returned `db`, then did a plain `docker restart` with no compose/env changes — the entrypoint log still reported `Found DB_HOST='mysql' — expected 'db'` and "corrected" it. Two real side effects beyond log noise: (1) `wp config set` on `DB_HOST`/`DB_USER`/`DB_PASSWORD`/`DB_NAME` converts them from dynamic `getenv_docker(...)` calls into hardcoded literal strings — after this false "fix" ran once, changing `WORDPRESS_DB_PASSWORD` etc. in Dokploy's Environment tab and redeploying would silently stop taking effect, since the value was no longer wired to the env var; (2) it unnecessarily queued the full migration-fixer mu-plugin routine on every fresh install's second boot via the `ksm-migration-pending.txt` marker. Fixed by requiring the leading `'` in the lookbehind (`(?<='DB_HOST', ')[^']+`), so it only matches the literal single-quoted form `wp config set` actually produces, not a substring of `WORDPRESS_DB_HOST`. Verified both directions: repeated the restart-based reproduction above and confirmed no false mismatch is reported when nothing changed (log now reads `wp-config.php DB_HOST looks correct (not yet written)`), then separately corrupted `DB_HOST` to a literal wrong value with `wp config set` to confirm a genuine mismatch is still correctly detected and fixed on restart.
- **`WP_CACHE`/`WP_REDIS_HOST`/`WP_REDIS_PORT`/`MC_STORAGE_HOST`/`MC_STORAGE_PORT`/`MC_STORAGE_DB`/`DISABLE_WP_CRON` logged "already defined" PHP warnings on every request, on any site that had ever gone through the migration auto-fix path** — `WORDPRESS_CONFIG_EXTRA` (`docker-compose.yml`) defines these 7 constants via the base image's `eval(getenv_docker('WORDPRESS_CONFIG_EXTRA', ''))` mechanism, which re-reads the env var and re-defines them on **every single request**, not just on fresh installs as this file's own comments previously assumed. Separately, `wordpress/docker-entrypoint-custom.sh`'s migration auto-fix loop and its `DISABLE_WP_CRON` enforcement block used `wp config has <name>` to decide whether a constant needed restoring — but `wp config has` only parses literal `define()` text in `wp-config.php` and cannot see constants defined dynamically inside `eval()`. It always reported these 7 as "missing," so the first time a site's `DB_HOST` mismatch was ever detected (e.g. after a Migrate Guru migration), the script inserted a second, literal `define()` for each — permanently colliding with the `eval()`-based definition on every request from then on. Root-caused by pulling the real `wp-config-docker.php` from the `wordpress:php8.3-fpm` image and, separately, by inspecting an affected site's actual `wp-config.php` (confirmed the literal duplicates sit immediately after the `eval()` block, exactly matching the constants list in the migration-fix loop). Fixed with a new `wp_config_extra_intact()` check: the migration-fix loop and `DISABLE_WP_CRON` block now skip the literal `define()` insert whenever `WORDPRESS_CONFIG_EXTRA`'s `eval()` mechanism is still present in the file, only falling back to a literal insert if that mechanism is genuinely gone (e.g. a migration tool replaced `wp-config.php` wholesale). A new `remove_redundant_config_extra_duplicates()` runs on every boot and strips any already-duplicated literal `define()`s for these 7 constants — self-heals already-affected sites automatically on their next redeploy, no manual `wp config delete` needed. Verified directly: built the image, brought up a fresh install, restarted the container to force the migration-fix path to run, and confirmed the entrypoint log shows `DISABLE_WP_CRON covered by WORDPRESS_CONFIG_EXTRA every request; no literal define() needed` with no `WP_CACHE`/`WP_REDIS_*`/`MC_STORAGE_*` `wp config set` calls and no "already defined" warnings anywhere in the container logs.

### Changed
- `docker-compose.yml`, `blueprints/dokploypress/docker-compose.yml`, `wordpress/docker-entrypoint-custom.sh` — Default `PHP_MEMORY_LIMIT` `256M` → `384M`. Stock defaults set this equal to `PHP_UPLOAD_MAX_FILESIZE`/`PHP_POST_MAX_SIZE` (also `256M`), which left zero memory headroom to actually *process* a max-size upload (GD thumbnail generation on a large image needs well above the raw file size) — a legitimate upload at the stated limit could fail with an out-of-memory error. `384M` (1.5x) gives real headroom without the full 2x some hosting guidance suggests, chosen to keep the resulting PHP-FPM worst-case memory math (below) from growing too far past what the project already shipped as an accepted, documented tradeoff.
- `wordpress/docker-entrypoint-custom.sh` — Default `PHP_FPM_MAX_CHILDREN` `5` → `6`, `PHP_FPM_MAX_SPARE_SERVERS` `3` → `4` (`START_SERVERS`/`MIN_SPARE_SERVERS` unchanged at `2`/`1` — PHP-FPM's `min_spare ≤ start ≤ max_spare` startup validation still holds: `1 ≤ 2 ≤ 4`). A deliberately modest bump, not a re-tune — the stock value of `5` is a documented cause of 502/504s even on a single low-traffic site (see `2.2.0`'s own changelog entry). Combined with the `PHP_MEMORY_LIMIT` bump above, the theoretical worst-case (`6 × 384M = 2.25G`) now runs somewhat ahead of the default `WORDPRESS_MEMORY_LIMIT=1G` container cap, up from stock's already-nonzero `5 × 256M = 1.28G` (see `SITE-MEMORY-EXHAUSTION-FIX.md` for a real site this bit once, at the smaller ratio). This is a known, accepted, and already-documented tradeoff class for this project (workers rarely all peak simultaneously in practice) — not a new risk being introduced quietly; operators pushing either value further for a specific site should raise `WORDPRESS_MEMORY_LIMIT` proportionally, per the existing sizing formula in README's "PHP-FPM Pool Settings" section. Verified directly: built the image, confirmed `memory_limit => 384M` in `php -i` output and the generated `zz-dokploypress-pool.conf` shows the new pool values, and confirmed PHP-FPM starts successfully (doesn't hit the startup validation failure) with the new numbers.
- `nginx/Dockerfile` — Base image `nginx:alpine` → `nginx:1.30-alpine` (current stable branch).
- `wordpress/Dockerfile` — Base image `wordpress:php8.3-fpm` → `wordpress:php8.4-fpm`. PHP 8.5 was considered per the existing decision rule in `IMPLEMENTATION_PLAN.md` (WordPress core and the PECL `redis` extension both fully support it already) but the official `wordpress:php8.5-fpm` image is still beta-only on Docker Hub — re-check this at the next version pass.
- `docker-compose.yml`, `blueprints/dokploypress/docker-compose.yml` — Pinned every previously-floating image tag: `redis:alpine` → `redis:8-alpine` (Redis 8 is AGPLv3, an OSI-approved open-source license again, unlike the source-available-only 7.4-7.8 releases), `phpmyadmin/phpmyadmin:latest` → `phpmyadmin/phpmyadmin:5`, `alpine:latest` → `alpine:3` (`wp-cron` service), `atmoz/sftp:latest` → `atmoz/sftp:alpine` (no numbered release tags exist upstream — `:alpine` is the only non-`latest` channel it publishes, noted in a compose comment).
- `docker-compose.yml`, `blueprints/dokploypress/docker-compose.yml` — `db` image `mariadb:10.6` → `mariadb:11.8` (current LTS; support through June 2028, two years past `11.4`). **This is not a drop-in tag bump for existing installs** — see Added, below.
- `wordpress/Dockerfile` — Pinned the two remaining build-time artifacts that were still floating (`IMPLEMENTATION_PLAN.md`, Task 1.2 — missed in the initial version-pin pass, only 1.1's image tags were done then). WP-CLI: `gh-pages/phar/wp-cli.phar` (always-latest) → tagged release `v2.12.0`, with a `wp --version --allow-root` check added in the same `RUN` layer so the build fails loudly if the pinned binary is ever broken. `php-fpm-healthcheck`: the always-moving `master` ref → tagged release `v0.6.0`. Verified directly: both download URLs confirmed resolving before pinning, then a full image build with `wp --version` printing `WP-CLI 2.12.0` in the build log.
- `nginx/default.conf.template` — Removed `X-XSS-Protection` header entirely (deprecated, removed from modern browsers, can introduce issues in older ones) and added `Referrer-Policy: strict-origin-when-cross-origin`.
- `docker-compose.yml`, `blueprints/dokploypress/docker-compose.yml` — **`phpmyadmin` moved behind the `tools` Compose profile**, same opt-in pattern as `sftp`. See the Breaking Change callout above. Verified directly: `docker compose config --services` with no profile lists neither `phpmyadmin` nor `sftp`; with `COMPOSE_PROFILES=tools` both are listed and `phpmyadmin` comes up healthy.
- `docker-compose.yml`, `blueprints/dokploypress/docker-compose.yml` — **`sftp` no longer falls back to the guessable default password `changeme_set_in_dokploy`.** A hard required-variable expansion (`${SFTP_PASSWORD:?...}`) was tried first and rejected: Compose interpolates the entire file before applying profile filtering, so it broke `docker compose config`/`up` for every deployment — including ones that never touch SFTP at all — not just ones using the `tools` profile without a password. Confirmed directly, not just in the abstract. Switched to an empty default (`${SFTP_PASSWORD:-}`) instead: verified directly that `atmoz/sftp` responds to an empty password by creating a **locked** account (`*` in `/etc/shadow`) rather than an unprotected or default-credentialed one — no login is possible for anyone, including a guessing attacker. Added a `healthcheck` (`test -n "$SFTP_PASSWORD"`) so a missing password shows as **unhealthy** in Dokploy instead of silently existing in a broken, un-loggable-into state. Verified all three states directly against a real container: no profile → neither service runs; `tools` profile + no password → `sftp` unhealthy, `phpmyadmin` healthy; `tools` profile + real password → `sftp` healthy with a genuine password hash in `/etc/shadow` (confirmed working login credential, not just a healthy status).
- **`README.md` rewritten; `docs/hosting-guide.md` trimmed and retitled to "DokployPress — Advanced Guide"** — the two had drifted into near-duplicates of each other (Stack Components, Quick Start, Post-Deploy Setup, the full Environment Variable Reference, Using WP-CLI, and several Troubleshooting entries all existed in both files). This wasn't hypothetical: the Stack Components table and the PHP settings table each silently went stale in `hosting-guide.md` (still showing `PHP 8.3`/`MariaDB 10.6`) while `README.md`'s copies got updated, purely because there were two places to remember — found and fixed twice in this same release. `README.md` is now the single, complete, start-to-finish document (deploy → configure → common tasks → troubleshooting), with every environment variable presented as copy-pasteable, comment-annotated `.env`-style blocks grouped by purpose (uploads, timeouts, caching, resource limits, optional tools) instead of bare tables scattered across two files. `docs/hosting-guide.md` keeps only what's genuinely too deep for the README — MariaDB/phpMyAdmin internals and root DB access, the full migration-from-another-host walkthrough, MilliCache/WP-Cron mechanics, the complete Multisite setup, and installing Dokploy itself — and now opens with an explicit pointer back to the README. Also fixed while consolidating: the "How Image Updates Work" table in the old guide claimed the custom GHCR images (`nginx`, `wordpress`, `plugin-installer`) are published as `:latest` and auto-update on Redeploy — they're actually version-pinned (e.g. `:2.2.0`) and have been for some time; the claim was simply never accurate. Removed entirely: stale version-specific upgrade notes for `v1.13.x`/`v1.14.0` that no longer serve a new reader (that's what `CHANGELOG.md` is for). `tests/multisite-regression-test.sh` updated to match — two assertions were checking content that moved from `docs/hosting-guide.md` to `README.md` (`WORDPRESS_CONFIG_EXTRA_PERSISTENT` docs) or was reworded (the multisite `define()` warning); confirmed by actually running the test, not just by inspection. Every internal anchor link in both files (and the cross-references from `CHANGELOG.md`, `docs/sftp-setup.md`, `docs/filebrowser-setup.md`, `docs/vscode-remote-setup.md`) verified by computing GitHub's heading-slug for every heading and diffing against every link target used — not spot-checked.

### Added
- `nginx/default.conf.template`, `nginx/docker-entrypoint.sh`, `docker-compose.yml`, `blueprints/dokploypress/docker-compose.yml` — New `NGINX_FASTCGI_TIMEOUT` env var (default `300`, matching prior hardcoded behavior exactly) makes `fastcgi_read_timeout`/`fastcgi_send_timeout` configurable from Dokploy's Environment tab, same as `PHP_MAX_EXECUTION_TIME` already was. Previously these were hardcoded in the template with no way to change them without editing the file and rebuilding — meaning raising `PHP_MAX_EXECUTION_TIME` alone (e.g. for a slow import job) did not prevent a 504, since Nginx would still give up on PHP-FPM at the hardcoded 300s regardless of what PHP itself was allowed to run for. `fastcgi_connect_timeout` (TCP handshake to the internal `php-fpm` upstream, effectively instant on the same Docker network) intentionally left hardcoded — not a realistic operator need. Verified directly: default value unchanged (`300` in the generated `/etc/nginx/conf.d/default.conf`, confirmed via `docker exec`), then a custom `NGINX_FASTCGI_TIMEOUT=120` confirmed applied to both directives in the generated config, `nginx -t` passing, and the site still serving correctly under the custom value.
- `nginx/security-headers.conf` (new file, copied to `/etc/nginx/snippets/security-headers.conf` in `nginx/Dockerfile`) — nginx only inherits `add_header` from a parent block when a location has none of its own; the `/healthz` location (its own `Content-Type`) and the static-asset location (its own `Cache-Control`) were both silently dropping `X-Frame-Options`/`X-Content-Type-Options`/`Referrer-Policy` as a result. Extracted into a shared snippet and `include`d in the `server` block plus both of those locations, so all three now carry the same headers. Verified directly: built the image, brought the full stack up, and confirmed via `curl -I` that `/`, `/healthz`, and a static asset (`wp-includes/js/jquery/jquery.min.js`) all return `X-Frame-Options`, `X-Content-Type-Options`, and `Referrer-Policy`, with `X-XSS-Protection` absent from all three.
- `docker-compose.yml`, `blueprints/dokploypress/docker-compose.yml` — New one-shot `db-preupgrade-snapshot` service and `db_backup` volume. Before `mariadb:11.8` ever opens an existing pre-11.x datadir, this service tars it into `db_backup/preupgrade-<version>-<date>.tar.gz` as a restore point — a one-time upgrade safety net, not a recurring backup. No-ops on fresh installs and on volumes already on 11.x (detected via the datadir's `mysql_upgrade_info` marker). `db` gained `MARIADB_AUTO_UPGRADE=1` and `depends_on: db-preupgrade-snapshot: condition: service_completed_successfully`, so the official image's automatic `mariadb-upgrade` handles existing 10.6 volumes with no manual steps. Verified directly against real Docker volumes: fresh install (no-op), pre-11.x datadir (snapshot taken, contents verified via `tar -t`), snapshot already exists (no-op, idempotent), already-on-11.x (no-op) — all four cases behave as designed.
- `tests/db-upgrade-regression-test.sh` — Brings the stack up pinned to `mariadb:10.6`, installs WordPress, writes a marker option, stops, brings the same volumes up on the real `docker-compose.yml` (`mariadb:11.8` + auto-upgrade), and verifies: both containers come back healthy, the marker option survived the in-place upgrade, `db-preupgrade-snapshot` produced a tarball, and that tarball restores onto a clean volume and boots cleanly under `mariadb:10.6`.
- `docs/hosting-guide.md` — New "Upgrading the Database (MariaDB 10.6 → 11.8)" section: what `MARIADB_AUTO_UPGRADE` does automatically, what it does **not** cover (a manual DB export before redeploying is still required — the only protection against an interrupted upgrade, since the upgrade is one-way), and the full restore procedure from a `db_backup` snapshot. Troubleshooting entry added for a healthcheck failing after the version bump. Third-party image update table updated to the pinned versions above.
- `README.md` — Concise "Upgrading the Database" note pointing to the full hosting-guide section; `_db_backup` added to the Volumes table; Stack Components table updated to PHP 8.4 / MariaDB 11.8.
- `README.md`, `docs/hosting-guide.md`, `docs/sftp-setup.md` — Documented phpMyAdmin's move behind `COMPOSE_PROFILES=tools` (new "phpMyAdmin (Optional)" section in README mirroring the existing SFTP one; "Setting Up phpMyAdmin Access" in the hosting guide now starts with enabling the profile) and SFTP's new locked-account-by-default / unhealthy-until-configured behavior. `docs/hosting-guide.md`'s Stack Components table also had stale `PHP 8.3` / `MariaDB 10.6` references corrected to `8.4` / `11.8` — missed in the earlier version-pin pass since `README.md` has its own separate copy of that table.
- `.github/dependabot.yml` (new file, `IMPLEMENTATION_PLAN.md` Task 1.3, previously deferred as optional) — Weekly `docker` ecosystem checks across every directory with a Dockerfile or a `docker-compose.yml` (root, `blueprints/dokploypress`, `nginx`, `wordpress`, `plugin-installer`) plus `github-actions` checks for the workflows under `.github/workflows/`. Now that Task 1 pinned everything away from `latest`/`master`, those pins need something watching for new releases or they just go stale silently — Dependabot opens a PR when one's available, it doesn't auto-merge anything. Doesn't cover the two build-time artifact URLs in `wordpress/Dockerfile` (WP-CLI, `php-fpm-healthcheck`) — those are plain `curl`/`wget` calls, not something Dependabot's `docker` ecosystem parses; re-check those by hand periodically. Verified the YAML is well-formed with a `yaml.safe_load` parse; GitHub-side schema validation only happens once this is actually pushed.

### Operator note

**Existing deployments:** on the next Redeploy, `db` will automatically run `mariadb-upgrade` against your existing volume via `MARIADB_AUTO_UPGRADE=1`, and `db-preupgrade-snapshot` will take an automatic safety-net snapshot first. The upgrade is **one-way** — there is no downgrade path back to `mariadb:10.6` other than restoring a backup. **A manual database export (phpMyAdmin or `mariadb-dump`) before redeploying is still required** — the automatic snapshot is a safety net for this specific upgrade, not a substitute for a real backup habit. See `docs/hosting-guide.md#upgrading-the-database-mariadb-106--118` for the full procedure.

---

## [2.3.0] - 08/08/2026

### Fixed
- **OPcache served stale bytecode after every deploy** — `docker-compose.yml` and `blueprints/dokploypress/docker-compose.yml` set `PHP_OPCACHE_VALIDATE=${PHP_OPCACHE_VALIDATE:-0}`, which maps to `opcache.validate_timestamps = 0` in `wordpress/docker-entrypoint-custom.sh`. With that setting, OPcache never re-checks file mtimes and keeps serving whatever bytecode it compiled on first request — indefinitely, until PHP-FPM restarts — so plugin/theme code changes did not take visible effect until the next container restart, despite clearing WP-level caches (Redis object cache, MilliCache), which are unrelated to OPcache. Default changed to `PHP_OPCACHE_VALIDATE=1` in both compose files and in the entrypoint's own fallback default, so deployed code changes take effect immediately without relying on the deploy process to restart PHP-FPM. Installs whose deploy process reliably restarts/reloads PHP-FPM after every push can set `PHP_OPCACHE_VALIDATE=0` in Dokploy Environment to recover the (small — validated on a 60s `opcache.revalidate_freq`) perf gain.

### Added
- `wordpress/docker-entrypoint-custom.sh` — New step 4b, `apply_persistent_config_extra()`, syncs a new `WORDPRESS_CONFIG_EXTRA_PERSISTENT` env var into a managed `wp-config.php` block on every container start, including already-provisioned sites. `WORDPRESS_CONFIG_EXTRA` (the base image's own mechanism) only writes constants on a fresh install, and the existing `env_file: .env` passthrough only reaches PHP via `getenv()` — neither gets an env var set in Dokploy's Environment tab to a plugin/theme constant read via `defined()`/bare-constant access on an existing site. Previously the only way to set such a constant was `wp config set ... --allow-root` run manually inside the container. Refactored the managed-block writer previously private to `apply_multisite_config()` into a shared `write_wp_config_block()` helper (parameterized by marker name and content) used by both functions, rather than duplicating the block-rewrite logic.
- `docker-compose.yml`, `blueprints/dokploypress/docker-compose.yml` — Forward `WORDPRESS_CONFIG_EXTRA_PERSISTENT` from Dokploy Environment into the container.
- `README.md`, `docs/hosting-guide.md` — Documented `WORDPRESS_CONFIG_EXTRA_PERSISTENT` and updated the `PHP_OPCACHE_VALIDATE` default/description.

---

## [2.2.0] - 24/07/2026

### Added
- `wordpress/docker-entrypoint-custom.sh` — PHP-FPM pool sizing (`PHP_FPM_PM`, `PHP_FPM_MAX_CHILDREN`, `PHP_FPM_START_SERVERS`, `PHP_FPM_MIN_SPARE_SERVERS`, `PHP_FPM_MAX_SPARE_SERVERS`) is now configurable via environment variables, written to `/usr/local/etc/php-fpm.d/zz-dokploypress-pool.conf` on every container start using the same pattern as the existing PHP/OPcache settings. Defaults match the base `wordpress:php8.3-fpm` image's stock `www.conf` exactly (`pm=dynamic`, `max_children=5`, `start_servers=2`, `min_spare_servers=1`, `max_spare_servers=3`) — installs that don't set these env vars see no behavior change. Previously this was hardcoded at the stock value with no way to raise it without a custom image, which was a common unstated cause of intermittent 502/504 errors and slow responses on higher-traffic or content-heavy sites: once 5 concurrent PHP workers were busy, further requests queued regardless of how much CPU/memory the container had available. Verified: built the image, confirmed the effective `php-fpm -tt` config matches stock when the vars are unset, and confirmed it picks up overridden values when set.
- `README.md` — New "PHP-FPM Pool Settings" section documenting the above, including a `cgi-fcgi`-based diagnostic command (using the `libfcgi-bin` package already installed for the healthcheck) to check PHP-FPM's live `/status` page for `max children reached`, and a warning that PHP-FPM validates `pm.min_spare_servers ≤ pm.start_servers ≤ pm.max_spare_servers` at startup — raising `PHP_FPM_MAX_CHILDREN` without scaling the spare-server settings proportionally can prevent php-fpm from starting at all.

---

## [2.1.4] - 23/07/2026

### Fixed
- **`plugin-installer/install-plugins.sh` — Redis Object Cache and MilliCache installed with root ownership on every site, breaking in-dashboard plugin updates** — `fix_plugin_permissions()` guarded its `chown` behind `if id www-data`, but the plugin-installer's `alpine:3.19` base image has no `www-data` user of its own (confirmed directly: `id www-data` returns "unknown user" on bare `alpine:3.19`). The guard silently failed on every run, so the chown never executed, and every plugin extracted by this sidecar (which runs as root — no `USER` directive in this image) stayed root-owned on the shared volume. The `wordpress` container's own `www-data` (UID 33, from the official `wordpress:php8.3-fpm` image) could then never overwrite those files, so WordPress's self-update ("Update Now" in wp-admin) failed with "The update cannot be installed because some files could not be copied. This is usually due to inconsistent file permissions." on 100% of sites, regardless of MilliCache version. Fixed by chowning to the numeric `33:33` directly — matching the UID:GID the `wordpress` image actually uses (also already the convention this stack uses elsewhere: the optional `sftp` service in `docker-compose.yml` defaults to `SFTP_UID=33` for the same reason) — instead of resolving a username that doesn't exist in this container. `fix_plugin_permissions()` already runs unconditionally on every plugin-installer start, including on redeploys of existing sites, so this self-heals already-affected installs on their next redeploy — no manual `chown` required. Verified directly: full `wp-content/plugins/` tree, recursively, is `www-data:www-data` after a fresh install with this fix.

---

## [2.1.3] - 23/07/2026

### Fixed
- **`plugin-installer/install-plugins.sh` — MilliCache installation failing on every attempt (regression in 2.1.2)** — `2.1.2` bumped the pinned MilliCache release to `v1.7.2`, whose release zip changed packaging: it now ships as a self-contained plugin zip with `millicache/millicache.php` already at its top level (previously the `v1.6.2` zip extracted flat, with no wrapping folder). The installer still extracted into a pre-created `wp-content/plugins/millicache/` directory, which double-nested the new zip's own `millicache/` folder to `wp-content/plugins/millicache/millicache/millicache.php` — verification then failed on all 3 retry attempts and the plugin installer container exited non-zero. Extraction now targets `wp-content/plugins/` directly and trusts the zip's own top-level folder, matching how Redis Object Cache is already installed. Verified by downloading and extracting the actual `v1.7.2` and `v1.7.4` release zips.

### Changed
- `plugin-installer/install-plugins.sh` — Bumped the pinned MilliCache release from `v1.7.2` to `v1.7.4` (upstream shipped both within the same week). Same caveat as `2.1.2`: this only affects **fresh** deployments — already-provisioned sites need the manual `wp plugin install <zip-url> --force --allow-root` + `wp millicache drop --allow-root` steps (see README) to pick up a newer version.

---

## [2.1.2] - 16/07/2026

### Changed
- `plugin-installer/install-plugins.sh` — Bumped the pinned MilliCache release from `v1.6.2` to `v1.7.2`. The installer is a one-shot sidecar that skips re-downloading if `wp-content/plugins/millicache/millicache.php` already exists, so this only changes what **fresh** deployments install — already-provisioned sites need a manual `wp plugin install https://github.com/MilliPress/MilliCache/releases/download/v1.7.2/millicache.zip --force --allow-root` (plus `wp millicache drop --allow-root`) to pick up the new version.

---

## [2.1.1] - 03/07/2026

### Changed
- `wordpress/docker-entrypoint-custom.sh` — Container startup log lines use the `[DokployPress]` prefix instead of the legacy `[KSM]` prefix. Purely cosmetic (stdout only, never persisted) — matched in `README.md` and `docs/hosting-guide.md` troubleshooting examples.
- `wordpress/docker-entrypoint-custom.sh` — The managed `wp-config.php` block for `WORDPRESS_MULTISITE_CONFIG` now uses `// BEGIN/END DOKPLOYPRESS WORDPRESS_MULTISITE_CONFIG` markers instead of `// BEGIN/END KSM WORDPRESS_MULTISITE_CONFIG`. **Operator note:** any already-deployed multisite site with `WORDPRESS_MULTISITE_CONFIG` set will get a second (harmless, duplicate) block inserted into `wp-config.php` on its next redeploy, since the entrypoint no longer recognizes the old marker to clean it up. Both blocks define the same constants with the same values, so PHP logs a non-fatal "constant already defined" notice per constant — no functional impact, no data loss. Safe to manually remove the stale old-marked block afterward.
- `tests/multisite-regression-test.sh` — Assertion updated to match the new multisite marker text.
- `tests/smoke-test.sh` — Smoke-test WordPress install title no longer references `KSM`.
- `README.md`, `docs/hosting-guide.md` — Removed the "Upgrading from 1.x?" callouts pointing at the retired migration docs (see Removed, below).

### Removed
- `docs/dokploypress-migration-guide.md` and `docs/upgrade-to-2.0.0.md` — Both covered the completed 1.x → 2.0.0 rebrand/image-path migration; nothing in them is relevant to current installs.

---

## [2.1.0] - 03/07/2026

### Added
- `docker-compose.yml` and `blueprints/dokploypress/docker-compose.yml` — `wordpress` service now loads an optional `env_file: .env`, forwarding every variable set in Dokploy's **Environment** tab into the WordPress container's process environment automatically. Theme/plugin-specific variables (e.g. a GitHub release update-checker token) work via `getenv()` immediately after being added in Dokploy — no compose edit or image rebuild needed per integration. (#1)

### Changed
- `README.md` — Documented the generic Environment-tab passthrough under a new **Custom / Third-Party Environment Variables** section, with a worked example and a verification step.

---

## [2.0.2] - 02/07/2026

### Changed
- `README.md`, `docs/hosting-guide.md`, and `docs/upgrade-to-2.0.0.md` — Clarified that WordPress-generated multisite `define(...)` lines must be stored inside `WORDPRESS_MULTISITE_CONFIG`, not entered as standalone Dokploy environment rows.
- Replaced remaining live-facing `ksmwpstack` examples, mu-plugin display names, and internal package headers with DokployPress naming.
- Renamed bundled mu-plugin files from `ksm-*.php` to `dokploypress-*.php`; the WordPress entrypoint removes the old filenames from existing volumes on redeploy to prevent duplicate mu-plugin loading.

---

## [2.0.1] - 02/07/2026

### Changed
- **Affiliation disclaimers** — README, `meta.json` template description, `docs/hosting-guide.md`, `docs/upgrade-to-2.0.0.md`, and `docs/dokploypress-migration-guide.md` state that DokployPress is unofficial and not affiliated with or endorsed by Dokploy.
- GitHub repository renamed `WPDokploystack` → `DokployPress`. Updated `meta.json`, `README.md`, `docs/hosting-guide.md`, and mu-plugin `Plugin URI` links.
- `wordpress/ksm-cache-bootstrap.php` and `wordpress/ksm-migration-fixer.php` — Plugin descriptions reference DokployPress.
- `README.md`, `docs/hosting-guide.md`, and `docs/upgrade-to-2.0.0.md` — GitHub deploys use Compose Path `./blueprints/dokploypress/docker-compose.yml` (GHCR images), not root `./docker-compose.yml` (local build).
- `tests/multisite-regression-test.sh` — Assert affiliation disclaimers in README and `meta.json`.

---

## [2.0.0] - 02/07/2026

### Added
- `blueprints/dokploypress/` — New Dokploy template blueprint (`id: dokploypress`) with `dokploypress-*` GHCR images.
- `docs/upgrade-to-2.0.0.md` — Production upgrade checklist: swap three image lines, keep `STACK_SLUG`, redeploy.

### Changed
- **DokployPress rebrand (2.0.0)** — Product identity, template id, and GHCR images renamed from `dokploy-wp-*` to `dokploypress-*`.
- `.github/workflows/build-images.yml` — Publishes `ghcr.io/krafty-sprouts-media-llc/dokploypress-{nginx,wordpress,plugin-installer}` only.
- `meta.json` — `id: dokploypress`, `name: DokployPress`, version `2.0.0`.
- `README.md` and `docs/hosting-guide.md` — DokployPress naming, template selection, and image references.
- `.github/workflows/release.yml` — Release title uses DokployPress.
- `tests/multisite-regression-test.sh` and `tests/build-workflow-regression-test.sh` — Assert DokployPress blueprint and CI paths.

### Removed
- `blueprints/ksm-wp-stack/` — Replaced by `blueprints/dokploypress/`. Existing deployments are unaffected until compose image lines are updated.

---

## [1.14.5] - 02/07/2026

### Fixed
- **Multisite Network Setup blocked by auto-activated cache plugins** — `ksm-cache-bootstrap.php` no longer re-activates Redis Object Cache and MilliCache while WordPress Network Setup is in progress (`WP_ALLOW_MULTISITE` true, `MULTISITE` not yet defined). Plugins can be deactivated in wp-admin and stay off until the network is created and `WORDPRESS_MULTISITE_CONFIG` is applied on redeploy.

### Changed
- `docs/hosting-guide.md` — Network Setup Phase 2 documents plugin deactivation and the bootstrap pause behaviour.
- `tests/multisite-regression-test.sh` — Assert cache bootstrap multisite pause guard exists.
- `meta.json` — Version bumped `1.14.4` → `1.14.5`.

---

## [1.14.4] - 02/07/2026

### Added
- `docs/dokploypress-migration-guide.md` — Phased migration plan for rebranding to DokployPress: identifier map, maintainer checklists (Phases 1–4), existing-install upgrade path, backup/rollback, and FAQ. Documents that repo/display renames do not affect Docker volumes or WordPress data when GHCR image paths and `STACK_SLUG` stay stable.

### Changed
- `README.md` — Link to the DokployPress migration guide and planned rebrand notice.
- `docs/hosting-guide.md` — Link to the DokployPress migration guide.
- `meta.json` — Version bumped `1.14.3` → `1.14.4`.

---

## [1.14.3] - 02/07/2026

### Fixed
- **`WORDPRESS_MULTISITE_CONFIG` on existing installs** — The WordPress entrypoint now writes env-provided multisite constants into a managed `wp-config.php` block on every redeploy. This makes the documented env-only Network Setup flow work for existing WordPress installs without duplicating unmanaged constants through `WORDPRESS_CONFIG_EXTRA`.

### Changed
- **Docker image build workflow speedup** — `.github/workflows/build-images.yml` now builds the WordPress, Nginx, and plugin-installer images in parallel using a matrix job instead of building them sequentially.
- **Plugin-installer image caching** — Removed the forced cold build for `plugin-installer`. Plugin downloads happen when the sidecar runs, not during Docker image build, so GitHub Actions layer caching is safe and avoids unnecessary rebuild work. Matrix builds use per-image cache scopes to prevent images from overwriting each other's cache metadata.
- **Blueprint tag update job** — Moved blueprint image tag updates into a separate job that runs only after all matrix image builds finish successfully.
- `meta.json` and blueprint image tags — Version bumped `1.14.2` → `1.14.3`.
- `tests/build-workflow-regression-test.sh` — Added checks to keep the build workflow parallel and cache-friendly.

---

## [1.14.2] - 02/07/2026

### Fixed
- **WordPress admin redirecting to `https://nginx/wp-login.php`** — Internal Docker requests can no longer trigger migration URL repair. The migration fixer now skips cron/container-host requests, and the WordPress entrypoint repairs `siteurl`/`home` from `WORDPRESS_PUBLIC_URL` only when the stored URL is an internal host such as `nginx`, `wordpress`, `localhost`, an IP address, or another non-domain container name.
- **Multisite setup environment mismatch** — The guide no longer tells users to replace the stack-managed `WORDPRESS_CONFIG_EXTRA`. Multisite constants generated by WordPress Network Setup now go into `WORDPRESS_MULTISITE_CONFIG`, which is appended to the existing stack config.

### Changed
- `docker-compose.yml` and `blueprints/ksm-wp-stack/docker-compose.yml` — Added `WORDPRESS_PUBLIC_URL` and appended `${WORDPRESS_MULTISITE_CONFIG:-}` to `WORDPRESS_CONFIG_EXTRA`.
- `template.toml` and `blueprints/ksm-wp-stack/template.toml` — Inject `WORDPRESS_PUBLIC_URL=https://${main_domain}` for Dokploy template deployments.
- `wordpress/docker-entrypoint-custom.sh` — Added startup repair for internal-host `siteurl`/`home` values.
- `wordpress/ksm-migration-fixer.php` — Version bumped `1.3.0` → `1.3.1`; internal requests are ignored before post-migration cleanup runs.
- `README.md` and `docs/hosting-guide.md` — Updated multisite setup and troubleshooting guidance for `https://nginx/wp-login.php`.
- `meta.json` and blueprint image tags — Version bumped `1.14.1` → `1.14.2`.
- `tests/multisite-regression-test.sh` — Added focused regression checks for multisite config and internal-host URL protection.

---

## [1.14.1] - 02/07/2026

### Fixed
- **Nginx startup crash in v1.14.0** — The `location ~ ^/files/(.*)$` block added for legacy WordPress multisite upload compatibility used `$blogid`, which is not a valid nginx variable. Nginx rejects configs containing undefined variables at startup, causing the health check to fail immediately on every deploy. The block has been removed. Modern WordPress (3.5+, 2013) stores multisite uploads at `wp-content/uploads/sites/N/` and serves them as ordinary static files via the existing `try_files` in `location /` — no special nginx rule is needed.
- **nginx/docker-entrypoint.sh** — Added `nginx -t` config validation step after `envsubst` so future config errors surface with a clear message immediately instead of manifesting as a silent health-check timeout.

### Changed
- `nginx/default.conf.template` — Removed the `location ~ ^/files/(.*)$` block; updated `/blogs.dir` comment to clarify it is a safe no-op on all modern installs.
- `nginx/docker-entrypoint.sh` — `nginx -t` validation added before `exec`.
- `docs/hosting-guide.md` — Nginx rewrites table updated to remove the `/files/` row; note added explaining modern WP multisite upload path.
- `meta.json` — Version bumped `1.14.0` → `1.14.1`.

---

## [1.14.0] - 02/07/2026

### Added
- **WordPress Multisite support** — New `WP_MULTISITE_MODE` environment variable controls multisite mode.
  Set to `subfolder` (path-based sub-sites) or `subdomain` (subdomain-based sub-sites) to enable Network Setup.
  Defaults to `disabled` — zero impact on existing single-site deployments.
- **`WP_ALLOW_MULTISITE` enforcement in entrypoint** — When `WP_MULTISITE_MODE` is `subfolder` or `subdomain`,
  the custom entrypoint (Step 4a) uses WP-CLI to ensure `WP_ALLOW_MULTISITE=true` is always present in
  `wp-config.php` on every container start. Idempotent — mirrors the existing `DISABLE_WP_CRON` enforcement.
  Fixes the "Tools → Network Setup" menu not appearing after manually adding the constant to wp-config.php.
- **Nginx multisite rewrites** — `nginx/default.conf.template` now includes:
  - `/wp-admin` trailing-slash redirect (both subfolder and subdomain modes).
  - Subfolder prefix-strip rewrites (`^(/[^/]+)?(/wp-.*)` and `^(/[^/]+)?(/.*\.php)`) — routes `/site1/wp-admin`, `/site1/wp-login.php`, etc. correctly in subfolder mode.
  - Legacy `/blogs.dir` and `/files/` upload-path compatibility locations (pre-WP 3.5, no-ops on modern installs).
  All rules are guarded by `!-e $request_filename` — safe no-ops on single-site installs.

### Changed
- `docker-compose.yml` — `WP_MULTISITE_MODE` env var added to `wordpress` service (default: `disabled`).
- `blueprints/ksm-wp-stack/docker-compose.yml` — Same `WP_MULTISITE_MODE` env var added to blueprint.
- `wordpress/docker-entrypoint-custom.sh` v1.14.0 — Added Step 4a: multisite constant enforcement.
- `nginx/default.conf.template` — Added multisite rewrite rules and file header comment.
- `meta.json` — Version bumped `1.13.5` → `1.14.0`.

---

## [1.13.5] - 19/06/2026

### Fixed
- **Optional SFTP container port ambiguity** — Changed SFTP publishing from an anonymous host port to `${SFTP_PORT:-2222}:22`, so Dokploy deployments can use a predictable public SFTP port instead of a random Docker-assigned port.
- **SFTP path documentation** — Clarified that VPS SSH uses Docker volume paths like `/var/lib/docker/volumes/<stack-slug>_data/_data/`, while the optional SFTP container exposes the WordPress root as `/public_html` because the SFTP user is chrooted.

### Changed
- `docs/sftp-setup.md` and `README.md` — Added generic examples for SFTP paths and warned not to use VPS Docker volume paths through the SFTP container.
- `.gitignore` — Ignore local `config.txt` inspect dumps that may contain live deployment details.
- `blueprints/ksm-wp-stack/docker-compose.yml` — Image tags bumped to `1.13.5`.

---

## [1.13.4] - 09/06/2026

### Fixed
- **CI build failing on blueprint tag update** — The `sed` step added in v1.13.3 used `|` as the substitution delimiter while the ERE alternation `(nginx|wordpress|plugin-installer)` also contains pipe characters. GNU sed treated the first inner `|` as the end of the pattern, causing `unknown option to 's'` and aborting the workflow before images were pushed or blueprint tags were committed. Delimiter changed to `#`.

### Changed
- `blueprints/ksm-wp-stack/docker-compose.yml` — Image tags bumped to `1.13.4`.

---

## [1.13.3] - 09/06/2026

### Fixed
- **Blueprint image tags out of sync** — `blueprints/ksm-wp-stack/docker-compose.yml` was still pinned to `1.12.0` images after the `1.13.x` releases, meaning Dokploy deployments pulled the old WordPress image without the entrypoint fixes. Tags updated to `1.13.2` (current release).

### Changed
- `.github/workflows/build-images.yml` — Added two steps after the plugin-installer build: (1) `sed` replaces all three custom image tags in the blueprint compose with the current `meta.json` version, (2) `stefanzweifel/git-auto-commit-action` commits the change back to the repo with `[skip ci]` so it doesn't trigger a recursive build loop. Blueprint image tags will now always stay in sync automatically on every CI build.
- `blueprints/ksm-wp-stack/docker-compose.yml` — Image tags bumped from `1.12.0` → `1.13.3` for nginx, wordpress, and plugin-installer. From this release, the CI auto-update step keeps blueprint tags permanently in sync with `meta.json` on every build.

---

## [1.13.2] - 09/06/2026

### Fixed
- **`DISABLE_WP_CRON` not applied to existing installs** — `WORDPRESS_CONFIG_EXTRA` is only written to `wp-config.php` by the official WordPress Docker image on a fresh volume (first boot). Existing installs with an existing `wp-config.php` on the volume never received the constant, leaving WordPress's pseudo-cron still firing on page load despite the sidecar running.
- `wordpress/docker-entrypoint-custom.sh` v1.13.2 — Added step 4: on every container start, checks for `DISABLE_WP_CRON` via `wp config has` and surgically sets it via `wp config set --raw` if missing. Idempotent — only acts when the constant is absent; all other wp-config.php content is untouched.

---

## [1.13.1] - 09/06/2026

### Fixed
- **`wp-cron` container: `sh: syntax error: unexpected "&&"`** — The `>` (YAML folded block scalar) collapses newlines into spaces, which broke `&&`/`||` chaining inside the nested `sh -c "..."` string. Replaced with YAML list form (`command: [/bin/sh, -c, |...]`) and `if/then/fi` instead of `&&`/`||`. No escaping issues, no folding, works correctly in Alpine `sh`.
- Applies to both `docker-compose.yml` and `blueprints/ksm-wp-stack/docker-compose.yml`.

---

## [1.13.0] - 09/06/2026

### Added
- **WP-Cron sidecar service** (`wp-cron`) — Always-on Alpine container that triggers `wp-cron.php` every 5 minutes via the internal Docker network (`http://nginx/wp-cron.php?doing_wp_cron`). Bypasses public DNS and SSL overhead; runs reliably regardless of site traffic. Configurable interval via `WP_CRON_INTERVAL` env var (default: `300` seconds).
- `DISABLE_WP_CRON=true` constant added to `WORDPRESS_CONFIG_EXTRA` in both `docker-compose.yml` and `blueprints/ksm-wp-stack/docker-compose.yml` — prevents WordPress from spawning its own pseudo-cron on page load when the sidecar is managing scheduling.

### Changed
- `docker-compose.yml` — `wp-cron` service added with resource limits (`0.05` CPU / `32M` RAM), `restart: unless-stopped`, and `depends_on: nginx: healthy`.
- `blueprints/ksm-wp-stack/docker-compose.yml` — Same `wp-cron` service added (no resource limits block in blueprint to keep the template lean).
- `docs/hosting-guide.md` — Added `WP-Cron` to stack component table; new **WP-Cron — Reliable Scheduled Tasks** section covering how it works, log verification, interval tuning, and disabling; new `WP_CRON_INTERVAL` env var entry; **Upgrading to v1.13.0** guide for existing Option A and Option B installs.

---

## [1.12.0] - 05/06/2026

### Removed
- **Automatic database search-replace** — Removed from entrypoint and migration fixer. URL changes in post content, widgets, and plugin settings are left to **WP-CLI** (`wp search-replace`) or a user-installed plugin (e.g. Better Search Replace). Avoids stale `KSM_SITE_URL` env conflicts when Dokploy domains change after deploy.
- `KSM_SITE_URL` and `KSM_MIGRATION_OLD_URL` environment variables — no longer used by the stack.

### Changed
- `wordpress/ksm-migration-fixer.php` v1.3.0 — Still updates `siteurl`/`home` from the current request host; logs a reminder to run manual search-replace when needed.

---

## [1.11.0] - 05/06/2026

### Added
- **Automatic database search-replace on migration** — `wp search-replace` runs at **container start** (before php-fpm) when `ksm-migration-pending.txt` exists, so large DBs do not block HTTP requests or hit proxy timeouts. Fallback in `ksm-migration-fixer.php` v1.2.0 if `KSM_SITE_URL` was not set at boot.
- `KSM_SITE_URL` — Pre-filled in Dokploy template from `${main_domain}` (e.g. `https://thexplorion.com`). Used as the search-replace target URL.
- `KSM_MIGRATION_OLD_URL` — Optional override for the source URL when auto-detect from `siteurl` is wrong.

### Changed
- `blueprints/ksm-wp-stack/template.toml` — Inject `KSM_SITE_URL=https://${main_domain}` into stack environment.

---

## [1.10.0] - 05/06/2026

### Added
- `wordpress/ksm-migration-fixer.php` — Post-migration cleanup v1.1.0: flush stale Redis before reading options; restore `active_plugins` and theme from database; deactivate third-party cache plugins (WP Rocket, LiteSpeed, W3TC, etc.); remove foreign `object-cache.php` / `advanced-cache.php` drop-ins; re-enable Redis Object Cache + MilliCache drop-ins.

### Changed
- `wordpress/docker-entrypoint-custom.sh` — Strip migrated `WP_HOME` / `WP_SITEURL` from wp-config; auto-create `ksm-migration-pending.txt` when migration artefacts or wp-config mismatch are detected.

---

## [1.9.0] - 05/06/2026

### Fixed
- **GHCR `:latest` served stale plugin-installer image** — VPS pulls showed `Entrypoint: /install-redis-plugin.sh` (pre-1.8.0) while CI built from source. Plugin-installer image now built with `no-cache: true` to bust bad GHA layer cache.
- `blueprints/ksm-wp-stack/docker-compose.yml` — Pin images to version tag `1.9.0` (not bare `:latest`) and add `pull_policy: always` on nginx, wordpress, and plugin-installer.

### Changed
- `.github/workflows/build-images.yml` — Push both `:latest` and `:{version}` tags from `meta.json` for all three stack images.

---

## [1.8.9] - 05/06/2026

### Fixed
- `tests/smoke-test.sh` — Plugin installer wait loop now polls log output for the final success banner (`Cache plugins installed`) instead of checking container state, which was unreliable when container exit happened between iterations. Timeout extended to 6 min.

---

## [1.8.8] - 05/06/2026

### Fixed
- `wordpress/docker-entrypoint-custom.sh` — Replaced broken `docker-entrypoint.sh /bin/true` approach with a direct `cp` of `/usr/src/wordpress` on fresh volumes. This reliably copies WordPress core (including bundled mu-plugins) without calling the upstream entrypoint twice.
- `tests/smoke-test.sh` — Plugin installer wait loop now checks log content for success rather than relying on `--format '{{.ExitCode}}'` which varies across Docker Compose versions, fixing CI smoke test failures.

---

## [1.8.7] - 04/06/2026

### Fixed
- **Fresh install mu-plugins missing** — `docker-entrypoint-custom.sh` deployed mu-plugins before the official WordPress tar extract on empty volumes, so they were wiped on first boot. Entrypoint now runs core setup first, then deploys mu-plugins.
- `plugin-installer/install-plugins.sh` — MilliCache download retries (3 attempts); `chown` plugins after install.
- `blueprints/ksm-wp-stack/docker-compose.yml` — `plugin-installer` `restart: on-failure` so a slow first boot can retry.

### Changed
- `wordpress/Dockerfile` — Bundle mu-plugins in `/usr/src/wordpress/wp-content/mu-plugins/` for fresh-volume extract.
- `tests/smoke-test.sh` — Assert KSM mu-plugins exist after stack start.
- `docs/hosting-guide.md` — Troubleshooting for missing MilliCache / inactive plugins on fresh installs.

---

## [1.8.6] - 04/06/2026

### Changed
- `README.md`, `docs/hosting-guide.md`, `docs/sftp-setup.md` — Document real Dokploy behaviour: `STACK_SLUG` is pre-filled in Environment after template Create (matches service ID under stack name); replace with short project slug before first Deploy. Clarify WordPress files live in `.../<slug>_data/_data/`, not the volume folder root alone.

---

## [1.8.5] - 04/06/2026

### Changed
- `.github/workflows/build-images.yml` and `.github/workflows/smoke-test.yml` — Added path filters so docs-only commits skip image rebuilds and the integration smoke test.

---

## [1.8.4] - 04/06/2026

### Changed
- `README.md`, `docs/hosting-guide.md`, `docs/sftp-setup.md`, `docs/filebrowser-setup.md` — Replaced real site name in `STACK_SLUG` examples with generic `mysite` placeholder.

---

## [1.8.3] - 04/06/2026

### Fixed
- **CI smoke test** — `tests/.env.test` was excluded by `.gitignore` (`/.env.*/`) and never reached GitHub, causing `couldn't find env file` on Actions. Renamed to committed `tests/smoke-test.env` and updated `tests/smoke-test.sh`.

---

## [1.8.2] - 04/06/2026

### Added
- **`STACK_SLUG` environment variable** — Optional short name for Docker volumes. When set before first deploy, volumes are `{slug}_data`, `{slug}_db_data`, `{slug}_redis_data` instead of long Dokploy `COMPOSE_PROJECT_NAME` values. Template auto-fills from Dokploy `${APP_NAME}`; override in Environment before first Deploy for a short prefix (documented step-by-step in README and hosting guide).
- `README.md` — **Acknowledgments** section crediting [itsmereal/dokploy-wp](https://github.com/itsmereal/dokploy-wp) and Al-Mamun Talukder.

### Fixed
- `template.toml` — `${slug}` is not a Dokploy template variable; `STACK_SLUG` now uses Dokploy-injected `${APP_NAME}` so it resolves correctly at deploy time.

### Changed
- Template **id** `ksm-wp-stack`, **display name** **KSM WordPress Stack** (`meta.json`).
- Blueprint folder renamed `blueprints/wordpress-redis-stack/` → `blueprints/ksm-wp-stack/`.
- `docker-compose.yml` and `blueprints/ksm-wp-stack/docker-compose.yml` — Named volumes use `STACK_SLUG` with fallback to `COMPOSE_PROJECT_NAME`.
- `blueprints/ksm-wp-stack/template.toml` — Passes `STACK_SLUG` from Dokploy-injected `${APP_NAME}` (override in Environment before first deploy for a shorter prefix).
- `README.md`, `docs/hosting-guide.md`, `docs/sftp-setup.md`, `docs/filebrowser-setup.md` — Template name, volume path, and `STACK_SLUG` documentation updated.
- `README.md` and `docs/hosting-guide.md` — Clarified `STACK_SLUG` is not a Dokploy wizard prompt; added explicit Create → Environment → Deploy steps for short volume names; per-service image update table added.

### Notes
- Existing deployments keep their current volume names. Changing `STACK_SLUG` after deploy creates new empty volumes; data remains in old volumes until manually migrated.

---

## [1.8.1] - 04/06/2026

### Added
- **SFTP service (optional `tools` profile)** — Built into `docker-compose.yml` and blueprint compose. Off by default; enable with `COMPOSE_PROFILES=tools` + `SFTP_PASSWORD` in Dokploy Environment, then redeploy. Mounts the same `wordpress_data` volume as WordPress.
- `tests/smoke-test.sh` — Full integration smoke test: starts the stack, installs WordPress, verifies Redis Object Cache + MilliCache plugins, runs `wp redis status`, `wp millicache test`, and checks HTTP cache behaviour.
- `tests/compose.override.yml` and `tests/.env.test` — Test overrides (published port `18080`) and non-production credentials for local/CI runs.
- `.github/workflows/smoke-test.yml` — Runs smoke test on every push/PR to `main` and on manual dispatch.

### Changed
- `docs/sftp-setup.md` — Documents real VPS file location (`/var/lib/docker/volumes/<project>_data/_data/`) and optional SFTP container enable steps. No prescribed migration-plugin paths.
- `README.md` and `docs/hosting-guide.md` — File access and SFTP enable docs corrected; Migrate Guru path instructions removed (users configure per their own connection).

### Fixed
- `plugin-installer/install-plugins.sh` — MilliCache GitHub zip extracts flat (not into a `millicache/` subfolder). Installer now extracts into `wp-content/plugins/millicache/` with `unzip -o` to avoid interactive prompts and partial installs.
- `wordpress/docker-entrypoint-custom.sh` — Avoid duplicate `define()` warnings by not writing cache constants to `wp-config.php` when `WORDPRESS_CONFIG_EXTRA` already supplies them.
- `wordpress/ksm-cache-bootstrap.php` — Skip bootstrap during WP-CLI runs to prevent activation side effects during `wp core install` and other commands.
- `wordpress/docker-entrypoint-custom.sh` — Moved cache plugin activation out of container start (was causing OOM/slow boots). Activation now runs via `ksm-cache-bootstrap` mu-plugin on the first HTTP request after WordPress is installed.

---

## [1.8.0] - 04/06/2026

### Added
- **MilliCache full-page caching** — integrated alongside Redis Object Cache. Both plugins are installed by the plugin-installer sidecar, activated and configured automatically by the WordPress entrypoint via WP-CLI (`wp plugin activate`, `wp redis enable`, `wp millicache drop`).
- `plugin-installer/install-plugins.sh` — Replaces `install-redis-plugin.sh`. Downloads Redis Object Cache (wordpress.org) and MilliCache v1.6.2 (GitHub release) into `wp-content/plugins`.
- `wordpress/docker-entrypoint-custom.sh` — Ensures `MC_STORAGE_HOST`, `MC_STORAGE_PORT`, and `MC_STORAGE_DB` wp-config constants; bootstraps cache plugins on every start when WordPress is installed.
- `wordpress/ksm-migration-fixer.php` — Post-migration step to re-activate MilliCache if present.
- `wordpress/ksm-cache-bootstrap.php` — Must-use plugin that activates cache plugins on the first HTTP request after WordPress setup (no redeploy required).

### Changed
- `docker-compose.yml` and `blueprints/wordpress-redis-stack/docker-compose.yml` — Added MilliCache wp-config constants to `WORDPRESS_CONFIG_EXTRA`; bumped default `REDIS_MAXMEMORY` from `256mb` to `512mb` to accommodate full-page HTML storage.
- `README.md` and `docs/hosting-guide.md` — Replaced manual Redis activation steps with automatic caching documentation; corrected MilliCache section (no Nginx rebuild required — uses `advanced-cache.php` drop-in, not Nginx FastCGI cache).
- `meta.json` — Version `1.8.0`; updated description and tags.

### Removed
- `plugin-installer/install-redis-plugin.sh` — Superseded by `install-plugins.sh`.

---

## [1.7.1] - 04/06/2026

### Added
- `.github/workflows/release.yml` — Automated GitHub Release creation on `v*.*.*` tag push. Extracts the relevant CHANGELOG.md section as the release body. Future version tags will automatically appear under GitHub Releases with formatted notes.

### Notes
- Retroactive tags `v1.1.0` through `v1.7.0` are available under the **Tags** tab on GitHub. To promote them to full Releases with notes, open each tag on GitHub and click **Create release from tag** — the release workflow only applies to future tag pushes.

---

## [1.7.0] - 04/06/2026

### Added
- `wordpress/docker-entrypoint-custom.sh` — **Layer 1: wp-config.php auto-fix.** On every container start, detects if `DB_HOST` in wp-config.php differs from the `WORDPRESS_DB_HOST` environment variable (indicating a migration tool has overwritten it). If mismatch is found, uses `wp config set` to surgically correct only: `DB_HOST`, `DB_USER`, `DB_PASSWORD`, `DB_NAME`, `WP_REDIS_HOST`, `WP_REDIS_PORT`, `WP_CACHE`. All other custom constants (`DISABLE_WP_CRON`, auth keys, table prefix, `WP_DEBUG`, etc.) are completely untouched.
- `wordpress/ksm-migration-fixer.php` — **Layer 2: Must-use plugin.** Deployed to `wp-content/mu-plugins/` by the entrypoint on every container start. Fires only when `ksm-migration-pending.txt` marker file exists. Handles: siteurl/home URL correction, rewrite rule flush, Redis cache flush, Migrate Guru artefact removal (`migrategurupull.php`, `mg_storage`), Migrate Guru destination deactivation, Redis Object Cache re-activation. Writes audit log to `wp-content/ksm-migration-fixer.log`. Removes marker after running so cleanup fires only once.
- `wordpress/Dockerfile` — Added `COPY ksm-migration-fixer.php /usr/local/lib/ksm/` step to bundle the mu-plugin inside the image (outside `wp-content`) so it cannot be overwritten by migration tools.

---

## [1.6.0] - 04/06/2026

### Added
- `docs/hosting-guide.md` — New **Updating the Stack** section replacing the brief settings-only note. Covers: version change categories (image vs compose vs docs), how `:latest` image pulls work on Redeploy, how compose changes reach Option A vs Option B deployments, data volume persistence guarantee, how to handle new required vs defaulted environment variables.

---

## [1.5.0] - 04/06/2026

### Added
- `docs/hosting-guide.md` — **Alternative Migration Method** section covering Migrate Guru plugin-based migration, including SFTP integration steps and note on usefulness for shared hosting sources.
- `docs/hosting-guide.md` — **Future Enhancements** section documenting MilliCache full-page Redis caching as a planned enhancement, including comparison table vs. current Redis Object Cache, and a step-by-step outline of what integration would require (Nginx config merge, image rebuild, redeploy).

---

## [1.4.0] - 04/06/2026

### Added
- `docs/hosting-guide.md` — Major expansion with four new sections:
  - **MariaDB & phpMyAdmin Full Walkthrough** — clarifies that MariaDB is bundled in the stack (not a separate install), shows internal Docker networking diagram, phpMyAdmin access setup, common tasks, and root access.
  - **How Services Are Connected** — ASCII diagram showing internal Docker network topology, explains container DNS resolution (`db`, `redis`), and why no manual connection configuration is needed.
  - **Renaming the Stack in Dokploy** — explains what is safe to rename, what renaming does not affect, and safe rename procedure with volume warning.
  - **Migrating WordPress from Local Disk** — full 8-step migration guide covering database export/import, file upload, `search-replace` for domain change, permission fix, and Redis re-activation.

---

## [1.3.0] - 04/06/2026

### Fixed
- `.github/workflows/build-images.yml` — GHCR requires image tags to be fully lowercase. Removed static `IMAGE_PREFIX` env var (which preserved the mixed-case org name `Krafty-Sprouts-Media-LLC`) and replaced with a `Set lowercase image prefix` step that uses `tr '[:upper:]' '[:lower:]'` to produce `ghcr.io/krafty-sprouts-media-llc/dokploy-wp` at runtime before any build steps execute.

---

## [1.2.0] - 04/06/2026

### Fixed
- `README.md` — Corrected template Base URL and manual compose URL from `itsmereal/dokploy-wp` to `Krafty-Sprouts-Media-LLC/WPDokploystack`.
- `blueprints/wordpress-redis-stack/docker-compose.yml` — Updated all three Docker image references (`nginx`, `wordpress`, `plugin-installer`) from `ghcr.io/itsmereal/...` to `ghcr.io/krafty-sprouts-media-llc/...` so the one-click template pulls from the org's own GHCR registry.

---

## [1.1.0] - 04/06/2026

### Added
- `docs/hosting-guide.md` — Comprehensive hosting guide adapted from the original article by Al-Mamun Talukder at [itsmereal.com](https://itsmereal.com/easily-host-wordpress-sites-using-dokploy-with-redis-and-nginx/), with full attribution and expanded reference tables.

### Changed
- `meta.json` — Updated `github` and `docs` links to point to the new **Krafty-Sprouts-Media-LLC/WPDokploystack** repository. Added `upstream` link referencing the original `itsmereal/dokploy-wp` source for attribution.
- Bumped version from `1.0.0` to `1.1.0`.

---

## [1.0.0] - Initial Import

### Added
- Initial import from [itsmereal/dokploy-wp](https://github.com/itsmereal/dokploy-wp) by Al-Mamun Talukder.
- Production-ready Docker Compose stack for WordPress on Dokploy.
- Services: WordPress (PHP 8.3 FPM), Nginx, MariaDB 10.6, Redis, phpMyAdmin, Plugin Installer.
- Dokploy one-click template (`template.toml`, `meta.json`).
- Existing docs: `filebrowser-setup.md`, `sftp-setup.md`, `vscode-remote-setup.md`.
- GitHub Actions workflows.
