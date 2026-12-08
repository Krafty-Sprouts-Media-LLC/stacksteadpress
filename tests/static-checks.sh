#!/bin/bash
# =============================================================================
# multisite-regression-test.sh
# StacksteadPress — Multisite release regression checks
#
# Checks, without Docker, that multisite and persistent constants stay
# configurable from variables, that the site address cannot learn an internal
# host, and that the Compose file keeps what Stackstead needs.
#
# Usage (from repo root):
#   bash tests/multisite-regression-test.sh
#
# @package StacksteadPress
# @since   1.0.0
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

E="${ROOT_DIR}/wordpress/stacksteadpress-entrypoint"
C="${ROOT_DIR}/stackstead/compose.yml"
F="${ROOT_DIR}/wordpress/stacksteadpress-migration-fixer.php"
B="${ROOT_DIR}/wordpress/stacksteadpress-cache-bootstrap.php"
K="${ROOT_DIR}/wordpress/stacksteadpress-config.php"

assert_file_contains "${E}" 'write_wp_config_block "WORDPRESS_MULTISITE_CONFIG"' "Entrypoint writes the managed multisite block"
assert_file_contains "${E}" 'write_wp_config_block "WORDPRESS_CONFIG_EXTRA_PERSISTENT"' "Entrypoint writes the persistent constants block"
assert_file_contains "${E}" 'write_wp_config_block "CORE"' "Entrypoint keeps the StacksteadPress block in wp-config.php"
assert_file_contains "${E}" 'WORDPRESS_PUBLIC_URL="${WORDPRESS_PUBLIC_URL:-${PUBLIC_URL:-}}"' "Site address falls back to Stackstead's PUBLIC_URL"
assert_file_contains "${E}" 'is_internal_url' "Entrypoint repairs internal site addresses"
assert_file_contains "${E}" 'Removed the old mu-plugin' "Entrypoint removes DokployPress mu-plugins"
assert_file_contains "${F}" 'is_internal_request' "Migration fixer detects internal requests"
assert_file_contains "${F}" 'wp_doing_cron' "Migration fixer skips cron requests"
assert_file_contains "${B}" 'stacksteadpress_cache_bootstrap_is_network_setup_pending' "Cache bootstrap pauses during multisite network setup"
assert_file_contains "${B}" "! file_exists( WP_CONTENT_DIR . '/object-cache.php' )" "Cache bootstrap runs WP-CLI only when object-cache.php is missing"
assert_file_contains "${K}" "getenv( 'REDIS_URL' )" "Config reads a managed Redis from REDIS_URL"
assert_file_contains "${K}" "'MC_STORAGE_PASSWORD'" "Config gives MilliCache the Redis password"
assert_file_contains "${K}" "'DISALLOW_FILE_EDIT'" "Config turns the dashboard code editor off by default"

# The Compose file, as Stackstead's import reads it.
assert_file_contains "${C}" 'WORDPRESS_DB_PASSWORD: ${DB_PASSWORD}' "WordPress uses the one DB_PASSWORD"
assert_file_contains "${C}" 'MARIADB_PASSWORD: ${DB_PASSWORD}' "MariaDB uses the one DB_PASSWORD"
assert_file_contains "${C}" '--save", "", "--appendonly", "no"' "Redis as an app keeps no save file"
for svc in mariadb worker; do
	awk -v s="  ${svc}:" '$0==s{f=1;next} f&&/^  [a-z]/{exit} f' "${C}" | grep -q 'one-copy-at-a-time: true' 		|| fail "${svc} must run one copy at a time"
	pass "${svc} runs one copy at a time"
done
# 1.1.0: the worker is a scheduled part that runs one round (Stackstead #1426).
awk '$0=="  worker:"{f=1;next} f&&/^  [a-z]/{exit} f' "${C}" | grep -q 'schedule: "\* \* \* \* \*"' || fail "The worker must be scheduled every minute"
assert_file_contains "${C}" 'command: ["stacksteadpress-worker", "--once"]' "The worker runs one round per run"
# 1.1.0: Stackstead dumps MariaDB itself (Stackstead #1428, #96): no dump part.
if grep -Eq '^  mariadb-dump:' "${C}"; then
	fail "The Compose file still has the mariadb-dump part"
fi
pass "No dump part: Stackstead backs MariaDB up itself"
for bad in 'env_file' 'extends:' 'profiles:' 'dokploy-network' '$$' 'sh", "-c'; do
	if grep -Fq -- "${bad}" "${C}"; then
		fail "The Compose file holds '${bad}', which Stackstead's import refuses or no longer needs"
	fi
done
pass "The Compose file holds nothing Stackstead's import refuses"

echo ""
echo "=============================================="
echo "  STATIC CHECKS PASSED"
echo "=============================================="
