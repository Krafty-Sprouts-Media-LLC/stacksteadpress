# StacksteadPress guide

What the [README](../README.md) leaves out: moving a site in, restoring the database, reaching the database, and multisite.

- [Move a DokployPress site to StacksteadPress](#move-a-dokploypress-site-to-stacksteadpress)
- [Restore the database from a dump](#restore-the-database-from-a-dump)
- [Reach the database](#reach-the-database)
- [Multisite](#multisite)
- [How caching works](#how-caching-works)

---

## Move a DokployPress site to StacksteadPress

The site's files and its database come across; the new site is checked on its temporary address before the domain moves. The DokployPress site keeps serving until you change DNS.

1. **Make the new site.** Follow the README's steps 1 to 5, but skip WordPress's setup screen: the old database replaces it.
2. **On the Dokploy server, take a copy of the old site.** Its containers are named after the stack; `docker ps` lists them.

   ```bash
   # The database, consistent while the site runs
   docker exec <db-container> sh -c 'mariadb-dump -u wordpress -p"$MYSQL_PASSWORD" --single-transaction --quick --triggers --no-tablespaces wordpress' | gzip > site.sql.gz
   # The files
   docker run --rm -v <slug>_data:/site:ro -v "$PWD":/out alpine tar -czf /out/site-files.tar.gz -C /site wp-content
   ```

   Only `wp-content` is needed: WordPress itself comes from the image, and `wp-config.php` is made new.
3. **Upload both** in Stackstead: the app's **Files** tab, volume `wordpress`, **Upload**. Uploads of any size work there.
4. **Unpack them**, in the app's **Terminal**, part `web`:

   ```bash
   cd /var/www/html
   tar -xzf site-files.tar.gz
   gzip -dc site.sql.gz | mariadb -h mariadb -u wordpress -p"$WORDPRESS_DB_PASSWORD" wordpress
   rm site-files.tar.gz site.sql.gz
   wp search-replace 'https://old-domain.example' "$PUBLIC_URL" --all-tables --precise
   wp cache flush
   ```

   The `search-replace` line is only for trying the site on its temporary address first. Run it again with the addresses the other way round once the domain moves, or skip it and move the domain straight away.
5. **Deploy `web` once more** (**Deploy**, no changes needed), so the start-up repairs run against the moved site: they replace the old DokployPress mu-plugins and the old cache constants, and correct `DB_HOST` if the old `wp-config.php` came with the files.
6. **Check it** on the temporary address, signed in and signed out.
7. **Move the domain:** add it on `web` under **Domains**, then change its DNS at your DNS host. HTTPS starts once it points at the new server. Then stop the old stack in Dokploy.

Stackstead's own **Move from Dokploy** (in its docs) can copy a Dokploy Compose stack's volumes for you, but it moves the stack as DokployPress, not as StacksteadPress, and does not switch a stack yet. For a WordPress site, the steps above give the new stack.

---

## Restore the database from a dump

Stackstead backs up `mariadb`'s data folder while MariaDB runs, and a folder copied mid-write may not restore. The dump that `mariadb-dump` writes each night is consistent: restore from it.

1. **Get the dump back.** In Stackstead, open the app, then **Backups**, choose the moment, tick the part `mariadb-dump`, and choose **Restore into a test copy**. Check it, then **Apply**. The dumps from that night are back in the `mariadb-dumps` volume. (To use one of the newest three, which are already in the volume, skip this step.)
2. **Load it**, in the app's **Terminal**, part `mariadb-dump`:

   ```bash
   ls -lt /dumps
   stacksteadpress-db-dump --now     # first, a dump of the database as it is now
   gzip -dc /dumps/wordpress-20261206-023000.sql.gz | mariadb -h mariadb -u wordpress -p"$WORDPRESS_DB_PASSWORD" wordpress
   ```

   The dump holds each table's `DROP TABLE` and `CREATE TABLE`, so its tables replace the current ones. A table added since that night stays.
3. **Clear the caches** in the `web` terminal: `wp cache flush` and `wp millicache clear`.

The site's files restore the usual Stackstead way: **Backups** on `web`, volume `wordpress`.

---

## Reach the database

DokployPress had phpMyAdmin. On Stackstead:

- **A quick question:** the app's **Terminal**, part `mariadb-dump` (or `web`):

  ```bash
  mariadb -h mariadb -u wordpress -p"$WORDPRESS_DB_PASSWORD" wordpress
  ```

  Every line typed in a Stackstead terminal is recorded in Activity, and commands that cannot be undone are held until you confirm them.
- **As root:** from the `mariadb` part's terminal, `mariadb -u root -p"$MARIADB_ROOT_PASSWORD"`.
- **phpMyAdmin, if you want it:** add it as a part from the image `phpmyadmin:5` with `PMA_HOST=mariadb`, give it a domain, and remove it when done: it is a login page to the whole database on the internet.

`stackstead db connect` opens tunnels to databases Stackstead manages (PostgreSQL, Redis), not to MariaDB run as an app.

---

## Multisite

`WP_MULTISITE_MODE` set to `subfolder` or `subdomain` makes the web part set `WP_ALLOW_MULTISITE` in `wp-config.php` at each start, which shows **Tools, Network Setup**. The web server's multisite rewrites are on for every site and do nothing on a single site.

| | Subfolder | Subdomain |
|---|---|---|
| Sites at | `example.com/site1/` | `site1.example.com` |
| Domains in Stackstead | the one domain | **each site's name**, added on `web` under **Domains** |

Stackstead has no wildcard domain for an app, so in subdomain mode every site's name is added on its own.

1. **Turn on Network Setup:** set `WP_MULTISITE_MODE` to `subfolder` or `subdomain` on `web` and `worker` (shared variables do both), and deploy. The `web` log says `WP_ALLOW_MULTISITE set`.
2. **Run the wizard** in a private window (no page cache): deactivate every plugin, then **Tools, Network Setup**, the same type, **Install**. The cache plugins stay off while setup is pending; the cache bootstrap waits for it.
3. **Give the generated constants to Stackstead**, not to `wp-config.php`: copy WordPress's generated `define(...)` lines, exactly, as the value of one variable, `WORDPRESS_MULTISITE_CONFIG`, for example:

   ```php
   define( 'MULTISITE', true ); define( 'SUBDOMAIN_INSTALL', true ); define( 'DOMAIN_CURRENT_SITE', 'example.com' ); define( 'PATH_CURRENT_SITE', '/' ); define( 'SITE_ID_CURRENT_SITE', 1 ); define( 'BLOG_ID_CURRENT_SITE', 1 );
   ```

   Not as separate bare `define(...)` variables: they are PHP, read only from inside `WORDPRESS_MULTISITE_CONFIG`.
4. **Deploy.** The `web` log says `WORDPRESS_MULTISITE_CONFIG applied`. **My Sites** and **Network Admin** appear.

To turn it off: `WP_MULTISITE_MODE=disabled`, empty `WORDPRESS_MULTISITE_CONFIG`, deploy. Sub-sites made since become unreachable, so take a dump first (`stacksteadpress-db-dump --now`).

---

## How caching works

- **Redis Object Cache** keeps the results of database queries in Redis database 0.
- **MilliCache** keeps whole pages in Redis database 1 and serves a signed-out visitor's repeat visit without starting WordPress's themes and plugins. Signed-in visitors always get a fresh page.
- Both plugins are in the image, copied into the site when missing, and turned on with the first visit after WordPress is installed. If one is turned off or its drop-in file is lost, the next visit puts it back (at most once every 5 minutes).
- Their settings come from `stacksteadpress-config.php` in the image, loaded by a block in `wp-config.php` at every request: the Redis address (and password, when Stackstead manages Redis) follows the variables, so nothing in `wp-config.php` needs editing.
- Run only one full-page cache: other page cache plugins (WP Rocket, W3 Total Cache, WP Super Cache) fight over the same drop-in file. The migration fixer turns them off on a moved site.
