#!/bin/bash
# =============================================================================
# multisite-regression-test.sh
# DokployPress — Multisite release regression checks
#
# Verifies that multisite setup remains configurable through Dokploy environment
# variables and that migration URL repair cannot learn Docker-internal hosts.
#
# Usage (from repo root):
#   bash tests/multisite-regression-test.sh
#
# @package DokployPress
# @since   1.14.2
# =============================================================================

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

pass() {
	echo "[PASS] $*"
}

fail() {
	echo "[FAIL] $*"
	exit 1
}

assert_file_contains() {
	local file_path="$1"
	local expected="$2"
	local label="$3"

	if grep -Fq -- "${expected}" "${file_path}"; then
		pass "${label}"
		return 0
	fi

	fail "${label}: missing '${expected}' in ${file_path}"
}

assert_file_contains "${ROOT_DIR}/docker-compose.yml" 'WORDPRESS_MULTISITE_CONFIG=${WORDPRESS_MULTISITE_CONFIG:-}' "Main compose exposes multisite config env"
assert_file_contains "${ROOT_DIR}/docker-compose.yml" 'WORDPRESS_PUBLIC_URL=${WORDPRESS_PUBLIC_URL:-}' "Main compose exposes public URL env"
assert_file_contains "${ROOT_DIR}/blueprints/dokploypress/docker-compose.yml" 'WORDPRESS_MULTISITE_CONFIG=${WORDPRESS_MULTISITE_CONFIG:-}' "Blueprint compose exposes multisite config env"
assert_file_contains "${ROOT_DIR}/blueprints/dokploypress/docker-compose.yml" 'WORDPRESS_PUBLIC_URL=${WORDPRESS_PUBLIC_URL:-}' "Blueprint compose exposes public URL env"
assert_file_contains "${ROOT_DIR}/blueprints/dokploypress/template.toml" 'WORDPRESS_PUBLIC_URL=https://${main_domain}' "Blueprint template injects public URL"
assert_file_contains "${ROOT_DIR}/blueprints/dokploypress/docker-compose.yml" 'dokploypress-nginx' "Blueprint uses dokploypress GHCR images"
assert_file_contains "${ROOT_DIR}/template.toml" 'WORDPRESS_PUBLIC_URL=https://${main_domain}' "Root template injects public URL"
assert_file_contains "${ROOT_DIR}/wordpress/docker-entrypoint-custom.sh" 'repair_internal_site_url' "Entrypoint repairs internal site URLs"
assert_file_contains "${ROOT_DIR}/wordpress/docker-entrypoint-custom.sh" 'apply_multisite_config' "Entrypoint applies multisite config env"
assert_file_contains "${ROOT_DIR}/wordpress/docker-entrypoint-custom.sh" 'write_wp_config_block "WORDPRESS_MULTISITE_CONFIG"' "Entrypoint writes managed multisite block"
assert_file_contains "${ROOT_DIR}/wordpress/dokploypress-migration-fixer.php" 'is_internal_request' "Migration fixer detects internal requests"
assert_file_contains "${ROOT_DIR}/wordpress/dokploypress-migration-fixer.php" 'wp_doing_cron' "Migration fixer skips wp-cron requests"
assert_file_contains "${ROOT_DIR}/wordpress/dokploypress-cache-bootstrap.php" 'dokploypress_cache_bootstrap_is_network_setup_pending' "Cache bootstrap pauses during multisite network setup"
assert_file_contains "${ROOT_DIR}/wordpress/docker-entrypoint-custom.sh" 'Removed legacy mu-plugin' "Entrypoint removes legacy KSM mu-plugin filenames"
assert_file_contains "${ROOT_DIR}/docs/hosting-guide.md" 'WORDPRESS_MULTISITE_CONFIG=' "Hosting guide documents multisite config env"
assert_file_contains "${ROOT_DIR}/docker-compose.yml" 'WORDPRESS_CONFIG_EXTRA_PERSISTENT=${WORDPRESS_CONFIG_EXTRA_PERSISTENT:-}' "Main compose exposes persistent config extra env"
assert_file_contains "${ROOT_DIR}/blueprints/dokploypress/docker-compose.yml" 'WORDPRESS_CONFIG_EXTRA_PERSISTENT=${WORDPRESS_CONFIG_EXTRA_PERSISTENT:-}' "Blueprint compose exposes persistent config extra env"
assert_file_contains "${ROOT_DIR}/wordpress/docker-entrypoint-custom.sh" 'apply_persistent_config_extra' "Entrypoint applies persistent config extra env"
assert_file_contains "${ROOT_DIR}/wordpress/docker-entrypoint-custom.sh" 'write_wp_config_block "WORDPRESS_CONFIG_EXTRA_PERSISTENT"' "Entrypoint writes managed persistent config block"
assert_file_contains "${ROOT_DIR}/README.md" 'WORDPRESS_CONFIG_EXTRA_PERSISTENT' "README documents persistent config extra env"
assert_file_contains "${ROOT_DIR}/docker-compose.yml" 'WORDPRESS_DISALLOW_FILE_EDIT=${WORDPRESS_DISALLOW_FILE_EDIT:-true}' "Main compose turns off the dashboard code editor by default"
assert_file_contains "${ROOT_DIR}/blueprints/dokploypress/docker-compose.yml" 'WORDPRESS_DISALLOW_FILE_EDIT=${WORDPRESS_DISALLOW_FILE_EDIT:-true}' "Blueprint compose turns off the dashboard code editor by default"
assert_file_contains "${ROOT_DIR}/docker-compose.yml" "defined('DISALLOW_FILE_EDIT') || define('DISALLOW_FILE_EDIT'" "Main compose defines DISALLOW_FILE_EDIT only once"
assert_file_contains "${ROOT_DIR}/blueprints/dokploypress/docker-compose.yml" "defined('DISALLOW_FILE_EDIT') || define('DISALLOW_FILE_EDIT'" "Blueprint compose defines DISALLOW_FILE_EDIT only once"
assert_file_contains "${ROOT_DIR}/README.md" 'WORDPRESS_DISALLOW_FILE_EDIT' "README documents the dashboard code editor switch"
for label in Main Blueprint; do
	compose="${ROOT_DIR}/docker-compose.yml"
	[ "${label}" = "Blueprint" ] && compose="${ROOT_DIR}/blueprints/dokploypress/docker-compose.yml"
	assert_file_contains "${compose}" 'memory: "${WORDPRESS_MEMORY_LIMIT:-2G}"' "${label} compose limits WordPress memory"
	assert_file_contains "${compose}" 'memory: "${DB_MEMORY_LIMIT:-1.5G}"' "${label} compose limits database memory"
	assert_file_contains "${compose}" 'memory: "${REDIS_MEMORY_LIMIT:-1280M}"' "${label} compose limits Redis memory"
	assert_file_contains "${compose}" '--save "" --appendonly no' "${label} compose runs Redis without a save file"
	if grep -Fq 'redis_data:/data' "${compose}"; then
		fail "${label} compose still mounts a Redis save volume"
	fi
	pass "${label} compose mounts no Redis save volume"
done
assert_file_contains "${ROOT_DIR}/wordpress/docker-entrypoint-custom.sh" 'FPM_MAX_SPARE="${FPM_MAX_CHILDREN}"' "Entrypoint keeps PHP-FPM max spare servers within max children"
assert_file_contains "${ROOT_DIR}/wordpress/dokploypress-cache-bootstrap.php" "! file_exists( WP_CONTENT_DIR . '/object-cache.php' )" "Cache bootstrap runs WP-CLI only when object-cache.php is missing"
assert_file_contains "${ROOT_DIR}/wordpress/dokploypress-cache-bootstrap.php" "get_transient( DOKPLOYPRESS_CACHE_BOOTSTRAP_LOCK )" "Cache bootstrap locks WP-CLI repairs with a transient"
assert_file_contains "${ROOT_DIR}/docs/hosting-guide.md" 'as separate bare `define(...)` environment rows' "Hosting guide warns against standalone multisite define rows"
assert_file_contains "${ROOT_DIR}/README.md" 'not affiliated with or endorsed by' "README documents Dokploy affiliation disclaimer"
assert_file_contains "${ROOT_DIR}/meta.json" 'Not affiliated with or endorsed by Dokploy' "Template description includes affiliation disclaimer"

echo ""
echo "=============================================="
echo "  MULTISITE REGRESSION CHECKS PASSED"
echo "=============================================="
