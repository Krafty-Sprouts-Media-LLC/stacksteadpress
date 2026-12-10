# =============================================================================
# StacksteadPress — the one image of the stack
#
# WordPress on FrankenPHP: PHP runs inside Caddy as one process that answers
# plain HTTP on port 8080, so the stack needs no Nginx and no PHP-FPM.
# Stackstead's own proxy does HTTPS, compression, the security headers and
# the upload limit in front of it.
#
# The same image runs three parts, each with its own command:
#   web           frankenphp (the default command): serves the site
#   worker        stacksteadpress-worker: WP-Cron and Action Scheduler
#   mariadb-dump  stacksteadpress-db-dump: the nightly dump part of sites made with 1.0
#
# Everything runs as www-data (uid 33, as in the official WordPress image), so
# no PHP request ever runs as root.
#
# @package StacksteadPress
# @since   1.0.0
# =============================================================================

# WordPress itself comes from the official image: the same core files and
# wp-config-docker.php that DokployPress sites already run.
FROM wordpress:php8.4-fpm AS wordpress

FROM dunglas/frankenphp:1-php8.4-trixie

# PHP extensions the official WordPress image has, plus Redis for the caches.
RUN install-php-extensions bcmath exif gd intl mysqli zip imagick opcache redis

# mariadb-client: the dump part's mariadb-dump (Debian trixie ships 11.8, the
# same major as the database). unzip: the bundled plugins.
RUN apt-get update \
    && apt-get install -y --no-install-recommends mariadb-client unzip less \
    && rm -rf /var/lib/apt/lists/*

# WP-CLI, pinned to a tagged release. /usr/local/bin/wp is a wrapper
# (wordpress/wp) that first gives it the database names of a managed database.
RUN curl -fsSL -o /usr/local/lib/wp-cli.phar https://github.com/wp-cli/wp-cli/releases/download/v2.12.0/wp-cli-2.12.0.phar \
    && chmod +x /usr/local/lib/wp-cli.phar \
    && php /usr/local/lib/wp-cli.phar --version --allow-root

# The production php.ini; the entrypoint adds the settings read from variables.
RUN cp "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini"

COPY --from=wordpress /usr/src/wordpress /usr/src/wordpress

# The two cache plugins are baked in and copied into a site that lacks them,
# so a new site needs no download at start (DokployPress had a separate
# plugin-installer container for this).
ARG MILLICACHE_VERSION=1.7.4
RUN mkdir -p /usr/src/stacksteadpress/plugins \
    && cd /tmp \
    && curl -fsSL -o redis-cache.zip https://downloads.wordpress.org/plugin/redis-cache.latest-stable.zip \
    && curl -fsSL -o millicache.zip "https://github.com/MilliPress/MilliCache/releases/download/v${MILLICACHE_VERSION}/millicache-${MILLICACHE_VERSION}.zip" \
    && unzip -q redis-cache.zip -d /usr/src/stacksteadpress/plugins \
    && unzip -q millicache.zip -d /usr/src/stacksteadpress/plugins \
    && test -f /usr/src/stacksteadpress/plugins/redis-cache/redis-cache.php \
    && test -f /usr/src/stacksteadpress/plugins/millicache/millicache.php \
    && rm -f /tmp/*.zip

COPY Caddyfile /etc/frankenphp/Caddyfile
COPY stacksteadpress-config.php stacksteadpress-migration-fixer.php stacksteadpress-cache-bootstrap.php stacksteadpress-db-env /usr/local/lib/stacksteadpress/
COPY stacksteadpress-entrypoint stacksteadpress-worker stacksteadpress-db-dump stacksteadpress-healthcheck stacksteadpress-site-address wp /usr/local/bin/
RUN chmod +x /usr/local/bin/stacksteadpress-* /usr/local/bin/wp

# www-data writes the PHP settings at start, Caddy's own state, and the site.
RUN mkdir -p /var/www/html /dumps /data/caddy /config/caddy \
    && chown -R www-data:www-data /var/www/html /dumps /data/caddy /config/caddy "$PHP_INI_DIR/conf.d" /usr/src/wordpress /usr/src/stacksteadpress

# www-data's home (/var/www) is not writable; WP-CLI keeps its cache here.
ENV WP_CLI_CACHE_DIR=/tmp/wp-cli-cache

# ImageMagick holds a photo uncompressed while WordPress makes its sizes:
# about 190 MB for a 24-megapixel one. Above these it works on disk instead,
# slower but bounded, so two large uploads at once fit in web's 512 MB
# (measured, 1.1.2). Set them on the part to change them.
ENV MAGICK_MEMORY_LIMIT=96MiB \
    MAGICK_MAP_LIMIT=192MiB \
    MAGICK_THREAD_LIMIT=1

USER www-data
WORKDIR /var/www/html
EXPOSE 8080

ENTRYPOINT ["stacksteadpress-entrypoint"]
CMD ["frankenphp", "run", "--config", "/etc/frankenphp/Caddyfile"]
