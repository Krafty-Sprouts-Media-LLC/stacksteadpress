#!/bin/bash
# =============================================================================
# docker-entrypoint-custom.sh
# DokployPress — WordPress container custom entrypoint
#
# Responsibilities:
#   1. Apply PHP/OPcache settings from environment variables
#   2. Ensure WordPress core files exist in volume (fresh installs)
#   3. Auto-correct wp-config.php if overwritten by a migration tool
#      (e.g. Migrate Guru) with host-specific values that don't match
#      this Docker stack's internal network configuration
#   3a. Repair siteurl/home if a Docker-internal host was stored
#   4. Enforce DISABLE_WP_CRON=true in wp-config.php via WP-CLI
#      (WORDPRESS_CONFIG_EXTRA only runs on fresh installs; this ensures
#       existing installs also get the constant on every container start)
#   4a. Enforce WP_ALLOW_MULTISITE in wp-config.php when WP_MULTISITE_MODE
#       is set to 'subfolder' or 'subdomain' — fixes missing Network Setup menu
#   4b. Sync WORDPRESS_CONFIG_EXTRA_PERSISTENT into wp-config.php on every
#       boot, for plugin/theme constants that must reach existing installs
#   5. Deploy DokployPress mu-plugins after core exists (avoids fresh-install wipe by tar extract)
#   6. Start php-fpm via upstream entrypoint
#      (Cache plugin activation runs via dokploypress-cache-bootstrap mu-plugin on first HTTP request.)
#
# @package DokployPress
# @since   1.7.0
# =============================================================================

set -e

# ---------------------------------------------------------------------------
# 1. PHP & OPcache settings from environment variables
# ---------------------------------------------------------------------------
PHP_INI_DIR="/usr/local/etc/php/conf.d"

cat > "${PHP_INI_DIR}/custom-settings.ini" << EOF
; Custom PHP Settings — Configurable via Environment Variables
; Generated at container start. Do not edit manually.
upload_max_filesize = ${PHP_UPLOAD_MAX_FILESIZE:-256M}
post_max_size       = ${PHP_POST_MAX_SIZE:-256M}
; 384M default (1.5x the 256M upload/post default above, not equal to it) —
; equal values meant a legitimate max-size upload had zero memory headroom
; left for PHP to actually process it (GD thumbnail generation on a large
; image needs well above the raw file size). Actual default lives in
; docker-compose.yml's PHP_MEMORY_LIMIT fallback; this one only matters if
; the container is ever run without that compose file.
memory_limit        = ${PHP_MEMORY_LIMIT:-384M}
max_execution_time  = ${PHP_MAX_EXECUTION_TIME:-300}
max_input_time      = ${PHP_MAX_INPUT_TIME:-300}
max_input_vars      = ${PHP_MAX_INPUT_VARS:-3000}
EOF

cat > "${PHP_INI_DIR}/opcache-settings.ini" << EOF
; OPcache Settings — Configurable via Environment Variables
; Generated at container start. Do not edit manually.
opcache.enable                 = 1
opcache.memory_consumption     = ${PHP_OPCACHE_MEMORY:-128}
opcache.interned_strings_buffer = 8
opcache.max_accelerated_files  = ${PHP_OPCACHE_MAX_FILES:-4000}
opcache.validate_timestamps    = ${PHP_OPCACHE_VALIDATE:-1}
opcache.revalidate_freq        = 60
opcache.fast_shutdown          = 1
opcache.enable_cli             = 0
EOF

# PHP-FPM pool sizing — max_children=6 (stock wordpress:php8.3-fpm image's
# www.conf ships 5) and max_spare_servers=4 (stock 3) are a deliberately
# modest bump over stock, not a re-tune: 5 concurrent workers is a known,
# documented cause of intermittent 502/504s even on a single low-traffic
# site (see README's "PHP-FPM Pool Settings" section). start_servers/
# min_spare_servers stay at stock's 2/1 — PHP-FPM requires
# min_spare_servers <= start_servers <= max_spare_servers, which 1/2/4
# still satisfies.
#
# Worst case (all workers simultaneously at the full memory_limit ceiling)
# is now 6 x 384M = 2.25G against the default WORDPRESS_MEMORY_LIMIT=2G
# container cap (1G before 3.3.0) — up from stock's already-nonzero 5 x 256M = 1.28G (see
# SITE-MEMORY-EXHAUSTION-FIX.md for how that one bit a real site once).
# This is a *theoretical* ceiling, not typical usage — PHP-FPM workers
# rarely all peak simultaneously at their full configured limit — and the
# same tradeoff already existed before this change, just at a smaller
# ratio. If you raise PHP_FPM_MAX_CHILDREN or PHP_MEMORY_LIMIT further for
# a specific site, raise WORDPRESS_MEMORY_LIMIT proportionally too (see
# the sizing formula in README's PHP-FPM Pool Settings section) — don't
# change one without the other.
#
# PHP-FPM refuses to start unless min_spare <= start <= max_spare <=
# max_children, and a refused start takes the whole stack down through the
# service_healthy dependencies (seen with MAX_CHILDREN=10, MAX_SPARE=14).
# Bad values are clamped into that order with a warning instead.

# Prints the variable's value, or the default when it isn't a positive
# whole number.
fpm_int() {
    local name="$1"
    local default="$2"
    local value="${!name:-${default}}"

    if ! [[ "${value}" =~ ^[0-9]+$ ]] || [ "${value}" -lt 1 ]; then
        echo "[DokployPress] ⚠️  ${name}='${value}' is not a positive whole number; using ${default}." >&2
        value="${default}"
    fi

    echo "${value}"
}

FPM_PM="${PHP_FPM_PM:-dynamic}"
case "${FPM_PM}" in
    dynamic|static|ondemand) ;;
    *)
        echo "[DokployPress] ⚠️  PHP_FPM_PM='${FPM_PM}' is not dynamic, static or ondemand; using dynamic." >&2
        FPM_PM="dynamic"
        ;;
esac

FPM_MAX_CHILDREN="$(fpm_int PHP_FPM_MAX_CHILDREN 6)"
FPM_START="$(fpm_int PHP_FPM_START_SERVERS 2)"
FPM_MIN_SPARE="$(fpm_int PHP_FPM_MIN_SPARE_SERVERS 1)"
FPM_MAX_SPARE="$(fpm_int PHP_FPM_MAX_SPARE_SERVERS 4)"

if [ "${FPM_MAX_SPARE}" -gt "${FPM_MAX_CHILDREN}" ]; then
    echo "[DokployPress] ⚠️  PHP_FPM_MAX_SPARE_SERVERS=${FPM_MAX_SPARE} is above PHP_FPM_MAX_CHILDREN=${FPM_MAX_CHILDREN}; using ${FPM_MAX_CHILDREN}." >&2
    FPM_MAX_SPARE="${FPM_MAX_CHILDREN}"
fi
if [ "${FPM_MIN_SPARE}" -gt "${FPM_MAX_SPARE}" ]; then
    echo "[DokployPress] ⚠️  PHP_FPM_MIN_SPARE_SERVERS=${FPM_MIN_SPARE} is above max spare servers (${FPM_MAX_SPARE}); using ${FPM_MAX_SPARE}." >&2
    FPM_MIN_SPARE="${FPM_MAX_SPARE}"
fi
if [ "${FPM_START}" -lt "${FPM_MIN_SPARE}" ]; then
    echo "[DokployPress] ⚠️  PHP_FPM_START_SERVERS=${FPM_START} is below min spare servers (${FPM_MIN_SPARE}); using ${FPM_MIN_SPARE}." >&2
    FPM_START="${FPM_MIN_SPARE}"
elif [ "${FPM_START}" -gt "${FPM_MAX_SPARE}" ]; then
    echo "[DokployPress] ⚠️  PHP_FPM_START_SERVERS=${FPM_START} is above max spare servers (${FPM_MAX_SPARE}); using ${FPM_MAX_SPARE}." >&2
    FPM_START="${FPM_MAX_SPARE}"
fi

cat > /usr/local/etc/php-fpm.d/zz-dokploypress-pool.conf << EOF
; PHP-FPM Pool Settings — Configurable via Environment Variables
; Generated at container start. Do not edit manually.
[www]
pm = ${FPM_PM}
pm.max_children = ${FPM_MAX_CHILDREN}
pm.start_servers = ${FPM_START}
pm.min_spare_servers = ${FPM_MIN_SPARE}
pm.max_spare_servers = ${FPM_MAX_SPARE}
EOF

echo "[DokployPress] PHP settings configured:"
echo "  upload_max_filesize : ${PHP_UPLOAD_MAX_FILESIZE:-256M}"
echo "  post_max_size       : ${PHP_POST_MAX_SIZE:-256M}"
echo "  memory_limit        : ${PHP_MEMORY_LIMIT:-384M}"
echo "  max_execution_time  : ${PHP_MAX_EXECUTION_TIME:-300}s"
echo "  OPcache memory      : ${PHP_OPCACHE_MEMORY:-128}MB"
echo "  PHP-FPM pm          : ${FPM_PM}"
echo "  PHP-FPM workers     : max_children=${FPM_MAX_CHILDREN} start=${FPM_START} min_spare=${FPM_MIN_SPARE} max_spare=${FPM_MAX_SPARE}"

WP_PATH="/var/www/html"
WP_CONFIG="${WP_PATH}/wp-config.php"
EXPECTED_DB_HOST="${WORDPRESS_DB_HOST:-db}"
EXPECTED_DB_USER="${WORDPRESS_DB_USER:-wordpress}"
EXPECTED_DB_NAME="${WORDPRESS_DB_NAME:-wordpress}"

normalize_public_url() {
    local url="${1%/}"

    case "${url}" in
        http://*|https://*)
            echo "${url}"
            ;;
        *)
            echo ""
            ;;
    esac
}

get_url_host() {
    php -r '
        $url = $argv[1] ?? "";
        $host = parse_url($url, PHP_URL_HOST);
        echo strtolower($host ?: "");
    ' "$1"
}

is_internal_url() {
    local url="$1"
    local host
    host="$(get_url_host "${url}")"

    if [ -z "${host}" ]; then
        return 0
    fi

    case "${host}" in
        nginx|wordpress|localhost)
            return 0
            ;;
    esac

    if php -r 'exit(filter_var($argv[1] ?? "", FILTER_VALIDATE_IP) ? 0 : 1);' "${host}"; then
        return 0
    fi

    case "${host}" in
        *.*)
            return 1
            ;;
        *)
            return 0
            ;;
    esac
}

repair_internal_site_url() {
    if [ -z "${WORDPRESS_PUBLIC_URL:-}" ]; then
        return 0
    fi

    if [ ! -f "${WP_CONFIG}" ]; then
        return 0
    fi

    if ! wp core is-installed --path="${WP_PATH}" --allow-root 2>/dev/null; then
        return 0
    fi

    local public_url
    public_url="$(normalize_public_url "${WORDPRESS_PUBLIC_URL}")"

    if [ -z "${public_url}" ]; then
        echo "[DokployPress] ⚠️  WORDPRESS_PUBLIC_URL must start with http:// or https://; skipping site URL repair."
        return 0
    fi

    local repaired=0
    local option
    local current_url

    for option in siteurl home; do
        current_url="$(wp option get "${option}" --path="${WP_PATH}" --allow-root 2>/dev/null || echo "")"

        if is_internal_url "${current_url}"; then
            wp option update "${option}" "${public_url}" --path="${WP_PATH}" --allow-root >/dev/null
            echo "[DokployPress] ✅ Repaired ${option}: ${current_url:-empty} → ${public_url}"
            repaired=1
        fi
    done

    if [ "${repaired}" = "1" ]; then
        wp cache flush --path="${WP_PATH}" --allow-root >/dev/null 2>&1 || true
        echo "[DokployPress] ✅ WordPress cache flushed after site URL repair."
    fi
}

# Writes (or removes, if content is empty) a managed, idempotent block of
# raw PHP into wp-config.php, identified by a marker name. Re-running with
# the same marker replaces the previous block rather than duplicating it —
# safe to call on every container start. Shared by apply_multisite_config()
# and apply_persistent_config_extra() below.
write_wp_config_block() {
    local marker="$1"
    local content="$2"

    php -r '
        $config_file = $argv[1] ?? "";
        $marker      = $argv[2] ?? "";
        $content     = trim($argv[3] ?? "");
        $begin       = "// BEGIN DOKPLOYPRESS " . $marker;
        $end         = "// END DOKPLOYPRESS " . $marker;

        if ( "" === $config_file || ! is_readable( $config_file ) || ! is_writable( $config_file ) ) {
            exit( 1 );
        }

        $contents = file_get_contents( $config_file );

        if ( false === $contents ) {
            exit( 1 );
        }

        $pattern  = "/\n?" . preg_quote( $begin, "/" ) . ".*?" . preg_quote( $end, "/" ) . "\n?/s";
        $contents = preg_replace( $pattern, "\n", $contents );

        if ( "" !== $content ) {
            $block = $begin . PHP_EOL . $content . PHP_EOL . $end . PHP_EOL;
            $stop  = "/* That" . chr( 39 ) . "s all, stop editing! Happy publishing. */";

            if ( false !== strpos( $contents, $stop ) ) {
                $contents = str_replace( $stop, $block . PHP_EOL . $stop, $contents );
            } else {
                $require_single = "require_once ABSPATH . " . chr( 39 ) . "wp-settings.php" . chr( 39 ) . ";";
                $require_double = "require_once ABSPATH . \"wp-settings.php\";";

                if ( false !== strpos( $contents, $require_single ) ) {
                    $contents = str_replace( $require_single, $block . PHP_EOL . $require_single, $contents );
                } elseif ( false !== strpos( $contents, $require_double ) ) {
                    $contents = str_replace( $require_double, $block . PHP_EOL . $require_double, $contents );
                } else {
                    $contents = rtrim( $contents ) . PHP_EOL . PHP_EOL . $block;
                }
            }
        }

        if ( false === file_put_contents( $config_file, $contents ) ) {
            exit( 1 );
        }
    ' "${WP_CONFIG}" "${marker}" "${content}"
}

apply_multisite_config() {
    if [ ! -f "${WP_CONFIG}" ]; then
        return 0
    fi

    local multisite_config="${WORDPRESS_MULTISITE_CONFIG:-}"

    case "${WP_MULTISITE_MODE:-disabled}" in
        subfolder|subdomain)
            ;;
        *)
            multisite_config=""
            ;;
    esac

    write_wp_config_block "WORDPRESS_MULTISITE_CONFIG" "${multisite_config}"

    if [ -n "${multisite_config}" ]; then
        echo "[DokployPress] ✅ WORDPRESS_MULTISITE_CONFIG applied to wp-config.php."
    else
        echo "[DokployPress] WORDPRESS_MULTISITE_CONFIG not active; managed multisite config block removed if present."
    fi
}

# ---------------------------------------------------------------------------
# Sync arbitrary plugin/theme wp-config constants from an env var, on every
# container start — not just fresh installs. WORDPRESS_CONFIG_EXTRA (the
# base image's own mechanism) only gets written on a fresh volume; a plugin
# expecting a defined() constant (not getenv()) never receives it on an
# already-provisioned site otherwise. Same managed-block pattern as
# WORDPRESS_MULTISITE_CONFIG above, but unconditional — no mode gating.
# ---------------------------------------------------------------------------
apply_persistent_config_extra() {
    if [ ! -f "${WP_CONFIG}" ]; then
        return 0
    fi

    local persistent_config="${WORDPRESS_CONFIG_EXTRA_PERSISTENT:-}"

    write_wp_config_block "WORDPRESS_CONFIG_EXTRA_PERSISTENT" "${persistent_config}"

    if [ -n "${persistent_config}" ]; then
        echo "[DokployPress] ✅ WORDPRESS_CONFIG_EXTRA_PERSISTENT applied to wp-config.php."
    else
        echo "[DokployPress] WORDPRESS_CONFIG_EXTRA_PERSISTENT not set; managed persistent config block removed if present."
    fi
}

# ---------------------------------------------------------------------------
# 2. Ensure WordPress core files exist in volume (fresh install only)
#    The official image ships WordPress in /usr/src/wordpress. On first boot
#    it copies it into /var/www/html. We replicate that same copy here so
#    mu-plugins bundled in /usr/src/wordpress/wp-content/mu-plugins/ land
#    in the volume before php-fpm starts — no separate entrypoint call needed.
# ---------------------------------------------------------------------------
if [ ! -f "${WP_PATH}/wp-includes/version.php" ]; then
    echo "[DokployPress] Fresh volume — copying WordPress core files..."
    cp -a /usr/src/wordpress/. "${WP_PATH}/"
    chown -R www-data:www-data "${WP_PATH}"
    echo "[DokployPress] ✅ WordPress core copied (includes bundled mu-plugins)."
fi

# ---------------------------------------------------------------------------
# Whether wp-config.php still has the base image's own
# `eval(getenv_docker('WORDPRESS_CONFIG_EXTRA', ''))` mechanism intact (see
# wordpress:php8.3-fpm's wp-config-docker.php). When present, it re-reads
# WORDPRESS_CONFIG_EXTRA and re-defines WP_CACHE/WP_REDIS_*/MC_STORAGE_*/
# DISABLE_WP_CRON on every single request — not just on fresh installs, as
# earlier comments in this file assumed. `wp config has`/`wp config set`
# can't see constants defined this way (they only parse literal define()
# text), so code that used them to decide these constants were "missing"
# would insert a second, literal define() — causing a harmless but
# permanent "already defined" PHP warning on every request from then on.
# Only fall back to WP-CLI-based restoration when this mechanism is
# genuinely gone (e.g. a migration tool replaced wp-config.php wholesale
# with a file that doesn't have it).
# ---------------------------------------------------------------------------
wp_config_extra_intact() {
    grep -q "getenv_docker('WORDPRESS_CONFIG_EXTRA'" "${WP_CONFIG}" 2>/dev/null
}

# ---------------------------------------------------------------------------
# One-time self-heal: strip stale literal define() duplicates for constants
# WORDPRESS_CONFIG_EXTRA's eval() already covers every request (see
# wp_config_extra_intact() above). Idempotent — no-ops once cleaned up.
# ---------------------------------------------------------------------------
remove_redundant_config_extra_duplicates() {
    if [ ! -f "${WP_CONFIG}" ] || ! wp_config_extra_intact; then
        return 0
    fi

    local constant
    for constant in WP_CACHE WP_REDIS_HOST WP_REDIS_PORT MC_STORAGE_HOST MC_STORAGE_PORT MC_STORAGE_DB DISABLE_WP_CRON; do
        if wp config has "${constant}" --path="${WP_PATH}" --allow-root --type=constant 2>/dev/null; then
            if wp config delete "${constant}" --path="${WP_PATH}" --allow-root --type=constant 2>/dev/null; then
                echo "[DokployPress] ✅ Removed redundant literal ${constant} define() (WORDPRESS_CONFIG_EXTRA already sets it every request)."
            fi
        fi
    done
}

remove_redundant_config_extra_duplicates

# ---------------------------------------------------------------------------
# 3. wp-config.php migration auto-fix (Layer 1)
#    Runs every container start. Safe to run repeatedly — only acts when
#    values are actually wrong. Fixes DB connection and Redis config so
#    WordPress can boot after a migration tool (e.g. Migrate Guru) has
#    overwritten wp-config.php with the source host's settings.
# ---------------------------------------------------------------------------
if [ -f "${WP_CONFIG}" ]; then
    # Read the DB_HOST currently written in wp-config.php. The leading `'`
    # in the lookbehind is required — without it, "DB_HOST', '" also matches
    # as a bare substring inside the base image's pristine, unmodified line
    # `getenv_docker('WORDPRESS_DB_HOST', 'mysql')`, spuriously capturing
    # "mysql" (the getenv_docker() fallback default) as a false DB_HOST
    # value on every site's first restart, before this file's DB_HOST line
    # has ever been converted to a literal `wp config set` value. With the
    # leading quote required, this only matches the literal single-quoted
    # form `wp config set` actually produces, e.g. `define( 'DB_HOST', 'db' )`.
    CURRENT_DB_HOST=$(grep -oP "(?<='DB_HOST', ')[^']+" "${WP_CONFIG}" 2>/dev/null || echo "")

    if [ -n "${CURRENT_DB_HOST}" ] && [ "${CURRENT_DB_HOST}" != "${EXPECTED_DB_HOST}" ]; then
        echo ""
        echo "[DokployPress] ⚠️  wp-config.php mismatch detected!"
        echo "[DokployPress]    Found DB_HOST='${CURRENT_DB_HOST}' — expected '${EXPECTED_DB_HOST}'"
        echo "[DokployPress]    Auto-correcting for Docker internal network..."

        # Fix database connection settings
        wp config set DB_HOST     "${EXPECTED_DB_HOST}"                  --path="${WP_PATH}" --allow-root
        wp config set DB_USER     "${EXPECTED_DB_USER}"                  --path="${WP_PATH}" --allow-root
        wp config set DB_PASSWORD "${WORDPRESS_DB_PASSWORD}"             --path="${WP_PATH}" --allow-root
        wp config set DB_NAME     "${EXPECTED_DB_NAME}"                  --path="${WP_PATH}" --allow-root

        # Restore cache constants only if a migration tool removed the
        # WORDPRESS_CONFIG_EXTRA eval() mechanism entirely (full wp-config.php
        # replacement). If that mechanism is still present, these constants
        # are already re-defined by it on every request — inserting literal
        # define()s here would just duplicate them (see wp_config_extra_intact()).
        if ! wp_config_extra_intact; then
            for constant in WP_CACHE:true:raw WP_REDIS_HOST:redis WP_REDIS_PORT:6379 MC_STORAGE_HOST:redis MC_STORAGE_PORT:6379 MC_STORAGE_DB:1:raw; do
                IFS=':' read -r name value flags <<< "${constant}"
                if ! wp config has "${name}" --path="${WP_PATH}" --allow-root 2>/dev/null; then
                    if [ "${flags}" = "raw" ]; then
                        wp config set "${name}" "${value}" --path="${WP_PATH}" --allow-root --raw
                    else
                        wp config set "${name}" "${value}" --path="${WP_PATH}" --allow-root
                    fi
                fi
            done
        fi

        echo "[DokployPress] ✅ wp-config.php corrected successfully."
        echo ""
        MIGRATION_DETECTED=1
    else
        echo "[DokployPress] wp-config.php DB_HOST looks correct (${CURRENT_DB_HOST:-not yet written})."
    fi

    # URL constants from the source host override database values — remove them
    # so WordPress uses siteurl/home from the migrated database (or fixer).
    for constant in WP_HOME WP_SITEURL; do
        if wp config has "${constant}" --path="${WP_PATH}" --allow-root 2>/dev/null; then
            wp config delete "${constant}" --path="${WP_PATH}" --allow-root
            echo "[DokployPress] ✅ Removed ${constant} from wp-config.php (stack uses database URLs)."
            MIGRATION_DETECTED=1
        fi
    done

fi

# ---------------------------------------------------------------------------
# 3a. Site URL repair for Docker-internal hosts
#     If a background/internal request caused siteurl/home to become "nginx",
#     restore them from WORDPRESS_PUBLIC_URL without touching valid domains.
# ---------------------------------------------------------------------------
repair_internal_site_url

# ---------------------------------------------------------------------------
# 4. Enforce DISABLE_WP_CRON constant in wp-config.php
#    WORDPRESS_CONFIG_EXTRA's eval() mechanism re-defines this on every
#    request as long as it's intact (see wp_config_extra_intact() above) —
#    that covers new and existing installs alike. Only fall back to a
#    literal WP-CLI define() when that mechanism is genuinely gone (e.g. a
#    migration tool replaced wp-config.php wholesale).
#    Idempotent — safe to run on every boot.
# ---------------------------------------------------------------------------
if [ -f "${WP_CONFIG}" ]; then
    if wp_config_extra_intact; then
        echo "[DokployPress] DISABLE_WP_CRON covered by WORDPRESS_CONFIG_EXTRA every request; no literal define() needed."
    elif ! wp config has DISABLE_WP_CRON --path="${WP_PATH}" --allow-root 2>/dev/null; then
        wp config set DISABLE_WP_CRON true --path="${WP_PATH}" --allow-root --raw
        echo "[DokployPress] ✅ DISABLE_WP_CRON set in wp-config.php (WP-Cron sidecar manages scheduling)."
    else
        echo "[DokployPress] DISABLE_WP_CRON already present in wp-config.php."
    fi
fi

# ---------------------------------------------------------------------------
# 4a. Enforce WP_ALLOW_MULTISITE constant when multisite mode is configured
#     Controls whether "Tools → Network Setup" appears in WP Admin.
#     Idempotent — uses WP-CLI, safe to run on every boot.
#
#     WP_MULTISITE_MODE values:
#       disabled  — (default) single-site install, no changes made
#       subfolder — multisite with path-based sub-sites (/site1, /site2)
#       subdomain — multisite with subdomain-based sub-sites (site1.domain.com)
#
#     NOTE: After "Tools → Network Setup" completes the wizard, WordPress
#     provides additional constants (MULTISITE, SUBDOMAIN_INSTALL, etc.).
#     Add those via WORDPRESS_MULTISITE_CONFIG in Dokploy and redeploy
#     — do NOT edit wp-config.php manually (it will be overwritten on restart).
# ---------------------------------------------------------------------------
if [ -f "${WP_CONFIG}" ]; then
    case "${WP_MULTISITE_MODE:-disabled}" in
        subfolder|subdomain)
            echo "[DokployPress] Multisite mode: ${WP_MULTISITE_MODE} — enforcing WP_ALLOW_MULTISITE..."
            if ! wp config has WP_ALLOW_MULTISITE --path="${WP_PATH}" --allow-root 2>/dev/null; then
                wp config set WP_ALLOW_MULTISITE true --path="${WP_PATH}" --allow-root --raw
                echo "[DokployPress] ✅ WP_ALLOW_MULTISITE set in wp-config.php (Tools → Network Setup now available)."
            else
                echo "[DokployPress] WP_ALLOW_MULTISITE already present in wp-config.php."
            fi
            apply_multisite_config
            ;;
        disabled|"")
            echo "[DokployPress] Multisite mode: disabled (single-site)."
            apply_multisite_config
            ;;
        *)
            echo "[DokployPress] ⚠️  Unknown WP_MULTISITE_MODE='${WP_MULTISITE_MODE}' — expected: disabled, subfolder, subdomain."
            apply_multisite_config
            ;;
    esac
fi

# ---------------------------------------------------------------------------
# 4b. Sync WORDPRESS_CONFIG_EXTRA_PERSISTENT into wp-config.php
#     Lets plugin/theme constants set in Dokploy's Environment tab (e.g. an
#     encryption key read via defined() rather than getenv()) reach
#     already-provisioned sites on redeploy — no SSH/WP-CLI needed.
#     Idempotent — safe to run on every boot.
# ---------------------------------------------------------------------------
apply_persistent_config_extra

# ---------------------------------------------------------------------------
# 5. Deploy DokployPress mu-plugins — always refresh from image bundle
# ---------------------------------------------------------------------------
MU_PLUGINS_DIR="${WP_PATH}/wp-content/mu-plugins"
mkdir -p "${MU_PLUGINS_DIR}"

deploy_mu_plugin() {
    local src="$1"
    local dest_name="$2"

    if [ ! -f "${src}" ]; then
        return 0
    fi

    local dest="${MU_PLUGINS_DIR}/${dest_name}"
    cp "${src}" "${dest}"
    chown www-data:www-data "${dest}"
    echo "[DokployPress] ✅ ${dest_name} deployed to mu-plugins/."
}

remove_legacy_mu_plugin() {
    local legacy_name="$1"
    local legacy_path="${MU_PLUGINS_DIR}/${legacy_name}"

    if [ -f "${legacy_path}" ]; then
        rm -f "${legacy_path}"
        echo "[DokployPress] ✅ Removed legacy mu-plugin ${legacy_name}."
    fi
}

deploy_mu_plugin "/usr/local/lib/dokploypress/dokploypress-migration-fixer.php" "dokploypress-migration-fixer.php"
deploy_mu_plugin "/usr/local/lib/dokploypress/dokploypress-cache-bootstrap.php" "dokploypress-cache-bootstrap.php"
remove_legacy_mu_plugin "ksm-migration-fixer.php"
remove_legacy_mu_plugin "ksm-cache-bootstrap.php"

# ---------------------------------------------------------------------------
# 5a. Auto-detect post-migration state and queue fixer on first HTTP request
#     Marker is consumed once by dokploypress-migration-fixer.php.
# ---------------------------------------------------------------------------
MARKER_FILE="${WP_PATH}/ksm-migration-pending.txt"

if [ -f "${WP_PATH}/migrategurupull.php" ] || [ -d "${WP_PATH}/mg_storage" ]; then
    MIGRATION_DETECTED=1
fi

if [ "${MIGRATION_DETECTED:-0}" = "1" ] && [ ! -f "${MARKER_FILE}" ]; then
    touch "${MARKER_FILE}"
    chown www-data:www-data "${MARKER_FILE}"
    echo "[DokployPress] ✅ Migration detected — ksm-migration-pending.txt marker created for fixer."
fi

# ---------------------------------------------------------------------------
# 6. Start php-fpm via upstream WordPress entrypoint
# ---------------------------------------------------------------------------
exec docker-entrypoint.sh "$@"
