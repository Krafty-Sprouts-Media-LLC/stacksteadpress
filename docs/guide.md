# StacksteadPress guide

What the [README](../README.md) leaves out: moving a site in, restoring the database, reaching the database, and multisite.

- [Move a DokployPress site to StacksteadPress](#move-a-dokploypress-site-to-stacksteadpress)
- [Update a site made with 1.0](#update-a-site-made-with-10)
- [Restore the database](#restore-the-database)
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
   gzip -dc site.sql.gz | mariadb -h "$WORDPRESS_DB_HOST" -u "$WORDPRESS_DB_USER" -p"$WORDPRESS_DB_PASSWORD" "$WORDPRESS_DB_NAME"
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

## Update a site made with 1.0

1.1.0 runs the worker as a scheduled part and lets Stackstead run MariaDB as a managed database. A site made with 1.0 takes it in two steps; the first is safe at any time.

1. **Take 1.1.0's file.** On the app, **More**, **Import a Compose file again**, and paste the new [`compose.yml`](../compose.yml) (at the top of the repository since 1.1.1). It stages the differences: `worker` becomes a part scheduled every minute that runs one round (`--once`), and `mariadb` gets its plain command. It says `mariadb-dump` is no longer in the file and keeps it: leave it for now, it is still your database's nightly dump. `mariadb`'s command changes too, so it restarts once when deployed: the site is down for up to a minute or two, so do this at a quiet time. Its memory setting stays as it was (`DB_INNODB_BUFFER_POOL_SIZE`: `256M` in 1.1.0's file, `96M` since 1.1.2). Review the staged changes and **Deploy**, with the deploy group `wordpress` on `1.1.0`. Then open `worker`, **Scheduled runs**: a run every minute, each ending **Succeeded**.
2. **Make `mariadb` a managed database**, once Stackstead has its button for it ([Stackstead #1567](https://github.com/Krafty-Sprouts-Media-LLC/Stackstead/issues/1567); until then, keep the site as it is after step 1). On `mariadb`, **Make it a managed database**: Stackstead copies the data into a new managed MariaDB with the site stopped for a few minutes, checks it, switches `web` and `worker` to it with their own user, and keeps the old part stopped with its data. Then delete the `mariadb-dump` part: Stackstead backs the managed database up itself.

---

## Restore the database

**A managed `mariadb`** (sites made with 1.1.0, or moved as above) restores the Stackstead way:

1. Open `mariadb`, then **Backups**. Choose **Restore** on the moment you want, and **Restore into a test copy**.
2. When it is **Ready to look at**, read its **Checks**: the database restored, with each table's rows. Open the copy's address to see the site on that data.
3. Choose **Apply**. An undo point is taken first, and **Undo** puts the database back for 7 days.
4. **Clear the caches** in the `web` terminal: `wp cache flush` and `wp millicache clear`.

The site's files restore the same way: **Backups** on `web`, volume `wordpress`.

**A site still on 1.0's `mariadb-dump` part** restores from its nightly dumps:

1. **Get the dump back.** Open the app, then **Backups**, choose the moment, tick the part `mariadb-dump`, and choose **Restore into a test copy**. Check it, then **Apply**. The dumps from that night are back in the `mariadb-dumps` volume. (To use one of the newest three, which are already in the volume, skip this step.)
2. **Load it**, in the app's **Terminal**, part `mariadb-dump`:

   ```bash
   ls -lt /dumps
   stacksteadpress-db-dump --now     # first, a dump of the database as it is now
   gzip -dc /dumps/wordpress-20261206-023000.sql.gz | mariadb -h mariadb -u wordpress -p"$WORDPRESS_DB_PASSWORD" wordpress
   ```

   The dump holds each table's `DROP TABLE` and `CREATE TABLE`, so its tables replace the current ones. A table added since that night stays.
3. **Clear the caches**, as above.

---

## Reach the database

DokployPress had phpMyAdmin. On Stackstead:

- **Change a few rows, a managed `mariadb`:** owners use **Look inside**, **Allow changes for 15 minutes** on `mariadb`. Stackstead takes a backup first and tries each change before it runs it.
- **A quick question from the terminal:** the app's **Terminal**, part `web`:

  ```bash
  mariadb -h "$WORDPRESS_DB_HOST" -u "$WORDPRESS_DB_USER" -p"$WORDPRESS_DB_PASSWORD" "$WORDPRESS_DB_NAME"
  ```

  Every line typed in a Stackstead terminal is recorded in Activity, and commands that cannot be undone are held until you confirm them.
- **phpMyAdmin, if you want it:** add it as a part from the image `phpmyadmin:5` with `PMA_HOST` set to the database's host, give it a domain, and remove it when done: it is a login page to the whole database on the internet.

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
