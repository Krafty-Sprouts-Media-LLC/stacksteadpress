# StacksteadPress

**WordPress for [Stackstead](https://github.com/Krafty-Sprouts-Media-LLC/Stackstead), by Krafty Sprouts Media.**

A ready WordPress stack you import into a Stackstead workspace: WordPress on FrankenPHP, MariaDB, Redis for the object cache and MilliCache's full-page cache, and a worker for WP-Cron and plugin queues. One import, one deploy, and the site is cached and backed up.

It is the successor of [DokployPress](https://github.com/Krafty-Sprouts-Media-LLC/DokployPress), changed to run the Stackstead way. What changed, and why, is in [CHANGELOG.md](CHANGELOG.md) under 1.0.0.

## The parts

| Part | What it does |
|---|---|
| `web` | WordPress on FrankenPHP: PHP 8.4 inside Caddy, one process, plain HTTP on 8080. Stackstead's proxy gives it its domain, HTTPS, compression and security headers. |
| `worker` | Runs WP-Cron and the Action Scheduler queue (WooCommerce, Writura and others) every minute, from WP-CLI, with no web time limit. A scheduled part: each run shows in **Scheduled runs** with how it ended, and a failed or missed run raises an alert. |
| `mariadb` | The database, MariaDB 11.8, run by Stackstead as a managed database (step 3 below): backed up every night as a dump, the backups tested by restoring them, and each app given its own database user. |
| `redis` | The object cache and the page cache. Best run as a Redis managed by Stackstead (step 3 below). |

`web` and `worker` run the same image, `ghcr.io/krafty-sprouts-media-llc/stacksteadpress`, and deploy together as the deploy group `wordpress`. Everything in it runs as `www-data`, never as root.

## Connect it to a Stackstead workspace

**Before you start:** a Stackstead control server **1.11.0 or later** with at least one server online, and the **owner** or **admin** role in the workspace (making a managed database needs it).

1. **The image.** The image is in GitHub's registry under the Krafty Sprouts Media organization. If its package is not public, add a registry login for `ghcr.io` in Stackstead under **Settings, Integrations**, with a GitHub token that has `read:packages`.
2. **An app and its environment.** In Stackstead, choose **New project**, name it after the site (for example `My Site`), keep the environment `production`, and pick its server.
3. **Import the stack.** On the app, choose **Import Compose file** and paste [`stackstead/compose.yml`](stackstead/compose.yml) as it is. Choose **Check the file**. Then:
   - For `redis`, under **Becomes**, choose **Managed database**. Stackstead runs it and links it to `web` and `worker`, which get `REDIS_URL`. After the import, open its settings and choose **Persistence: None**, **When memory is full: allkeys-lru**, and a memory limit of **512 MB**: it is a cache, so it starts empty after a restart and drops the least-used entries when full.
   - For `mariadb`, under **Becomes**, choose **Managed database**. Stackstead runs MariaDB 11.8 and links it to `web` and `worker`: the file's `WORDPRESS_DB_*` variables are dropped and the link fills them with each part's own user. The report also says the `depends_on` lines do not order starts: the web part waits for the database itself.
   - `DB_PASSWORD` and `DB_ROOT_PASSWORD` are made for you, random, stored as secrets. A managed `mariadb` does not use them; they are there for `mariadb` kept **As an app**, which still works (Stackstead then dumps it before copying its files).

   Choose **Import, staged**.
4. **Uploads.** Stackstead's proxy takes uploads of up to 100 MB. The stack allows 256 MB. On the `web` part, under **Domains**, set **Largest upload** to 256 MB, or to whatever you give `PHP_UPLOAD_MAX_FILESIZE`.
5. **Deploy.** Review the staged changes and choose **Deploy**. When `web` shows **Running**, open its temporary address and finish WordPress's setup screen. Visit the home page once while signed out: that turns the cache plugins on.
6. **Your domain.** On `web`, add the domain under **Domains** and point its DNS where Stackstead says. HTTPS starts once the name points at the server. WordPress takes the new address from Stackstead (`PUBLIC_URL`) at the next start.
7. **Backups.** With a backup storage added in Stackstead (**Backups, Storage**), every part backs up by itself each night at 03:00 UTC: the site's files (`web`), the database (`mariadb`, as a dump) and each part's settings. Check that **Coverage** shows the app **Covered**. To restore, open the part's **Backups** and choose **Restore into a test copy**: see [docs/guide.md](docs/guide.md#restore-the-database).

### Updates to new StacksteadPress versions

Each release publishes the image as `:<version>` and `:latest`. To take one, deploy the deploy group `wordpress` with the new tag (**Deploy a tag**). To have every site follow releases by itself:

- **Registry watching:** on the group `wordpress`, under **Deploy behaviour**, set the image repository to `ghcr.io/krafty-sprouts-media-llc/stacksteadpress` and watch `1.*`. Each new 1.x release then deploys by itself, with no downtime: a version that fails its health check never takes visitors.
- **From CI:** make a deploy token (**Settings, API tokens**, kind **Deploy**) for the group `wordpress`, and call `POST /api/v1/deploy` with `{"tag": "1.0.1"}` (see Stackstead's *Deploy from CI*). The call waits for the deploy and fails if it fails.

## Settings

Change a setting in the part's **Variables** in Stackstead (or the environment's shared variables, so `web` and `worker` both get it), then deploy. Nothing needs a new image.

| Variable | Default | What it does |
|---|---|---|
| `PHP_UPLOAD_MAX_FILESIZE`, `PHP_POST_MAX_SIZE` | `256M` | Largest upload. Move both together, and the proxy's **Largest upload** with them. |
| `PHP_MEMORY_LIMIT` | `384M` | PHP memory per request. Keep it above the upload size. |
| `PHP_MAX_EXECUTION_TIME`, `PHP_MAX_INPUT_TIME` | `300` | Seconds a request may run. There is no second web server limit to match any more. |
| `PHP_MAX_INPUT_VARS` | `3000` | Form fields per request. |
| `PHP_THREADS` | `6` | PHP requests that run at once (DokployPress: `PHP_FPM_MAX_CHILDREN`). With more, raise the part's memory limit too: about 80 MB each, plus room. |
| `PHP_OPCACHE_MEMORY`, `PHP_OPCACHE_MAX_FILES`, `PHP_OPCACHE_VALIDATE` | `128`, `4000`, `1` | OPcache. Leave validate at `1` so plugin updates show without a restart. |
| `DB_INNODB_BUFFER_POOL_SIZE` (on `mariadb` kept as an app) | `256M` | How much data MariaDB keeps in memory. Sites with 13,000 posts or more: `768M` to `1G`, with `mariadb`'s memory limit at 1.5 GB or more. A managed `mariadb` sets it to half its memory limit: raise the limit on its **Settings** instead. |
| `ACTION_SCHEDULER_RUNNER` (on `worker`) | `enabled` | `disabled` turns the queue runner off; WP-Cron still runs. |
| `WORDPRESS_ALLOW_XMLRPC` (on `web`) | `false` | `xmlrpc.php` answers 403, as password guessing often goes through it. Set `true` for Jetpack (WordPress.com reaches the site through it) or the WordPress mobile app's older features. |
| `WORDPRESS_DISALLOW_FILE_EDIT` | `true` | Keeps WP Admin's plugin and theme code editors off. `false` brings them back. |
| `WORDPRESS_PUBLIC_URL` | Stackstead's `PUBLIC_URL` | The site's address, used to repair an address WordPress stored wrongly. Set it only to override. |
| `WORDPRESS_CONFIG_EXTRA_PERSISTENT` | none | PHP written into `wp-config.php` at each start, for plugin constants, for example `define('MY_KEY', 'value');`. |
| `WP_MULTISITE_MODE`, `WORDPRESS_MULTISITE_CONFIG` | `disabled` | Multisite: see [docs/guide.md](docs/guide.md#multisite). |

Memory and CPU limits are part settings, under **Resources & copies**: `web` 2 GB, `mariadb` 1.5 GB, `worker` 512 MB. Each limit is a ceiling: a part that reaches it restarts, and the server and the other sites keep running.

Any other variable you add reaches WordPress through `getenv()`, for a theme or plugin licence key.

## Common tasks

- **WP-CLI:** open the app's **Terminal**, choose `web`, and run `wp plugin list`, `wp cache flush`, `wp redis status` or `wp millicache status`. It runs as `www-data`.
- **Files:** the **Files** tab on `web` shows the `wordpress` volume: browse, edit, upload and download. `wp-config.php` opens for admins and owners only.
- **A backup now** (before a risky change): open `mariadb`, then **Backups**, and choose **Back up now**.
- **Is caching working?** Signed out, a repeat visit to the home page comes from MilliCache. To see it, set `define('MC_CACHE_DEBUG', true);` in `WORDPRESS_CONFIG_EXTRA_PERSISTENT`, deploy, and look for `X-MilliCache-Status: hit` in the response headers.
- **Logs:** each part's output is on its **Logs** tab in Stackstead, searchable for 14 days.

More, including moving a DokployPress site, the database and multisite: [docs/guide.md](docs/guide.md).

## Testing this repository

```bash
bash tests/static-checks.sh   # no Docker: what the Compose file must keep
bash tests/smoke-test.sh      # Docker: the whole stack, built from this checkout
```

The smoke test runs `stackstead/compose.yml` with the image built locally, installs WordPress, and checks caching, blocked paths, the worker, and the dump part sites made with 1.0 still run. `--keep` leaves the stack running. GitHub Actions runs both on every pull request and on `main`, and publishes the image only when they pass.

## Acknowledgments

Started from DokployPress, itself based on [dokploy-wp](https://github.com/itsmereal/dokploy-wp) by **Al-Mamun Talukder** ([itsmereal.com](https://itsmereal.com)).

Maintained by [Krafty Sprouts Media LLC](https://github.com/Krafty-Sprouts-Media-LLC). WordPress is a trademark of the WordPress Foundation; StacksteadPress is not affiliated with or endorsed by it.

## License

MIT
