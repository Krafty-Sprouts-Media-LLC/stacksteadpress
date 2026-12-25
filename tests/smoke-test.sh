#!/bin/bash
# =============================================================================
# smoke-test.sh
# StacksteadPress — integration smoke test
#
# Runs compose.yml (the file imported into Stackstead) with the
# image built from this checkout, installs WordPress, and checks:
#   - the web part is healthy, runs as www-data, and answers on HTTP
#   - the cache plugins are in place and active, wp redis / millicache work
#   - MilliCache serves a repeat anonymous visit from its cache
#   - blocked paths (wp-config.php, xmlrpc.php, PHP in uploads) answer 403
#   - the worker runs WP-Cron and completes an Action Scheduler action, and
#     treats a busy queue as a wait, not a failure
#   - one worker round (--once, as Stackstead schedules it) exits 0, and
#     exits 1 when the database is down
#   - the dump part sites made with 1.0 still run writes a complete,
#     readable dump of the database
#
# Usage (from the repository root):
#   bash tests/smoke-test.sh
#   bash tests/smoke-test.sh --keep   # leave the stack running afterwards
#   bash tests/smoke-test.sh --built  # stacksteadpress:test is already built (CI)
#
# @package StacksteadPress
# @since   1.0.0
# =============================================================================

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMPOSE="docker compose -p stacksteadpress-smoke -f ${ROOT_DIR}/compose.yml -f ${ROOT_DIR}/tests/compose.override.yml --env-file ${ROOT_DIR}/tests/smoke-test.env"
KEEP_STACK=false
BUILD="--build"
TEST_HTTP_PORT="${TEST_HTTP_PORT:-18080}"
BASE_URL="http://127.0.0.1:${TEST_HTTP_PORT}"

for arg in "$@"; do
	case "${arg}" in
		--keep) KEEP_STACK=true ;;
		--built)
			BUILD="--no-build"
			export TEST_WEB_PULL_POLICY=never
			;;
	esac
done

pass() { echo "[PASS] $*"; }
fail() { echo "[FAIL] $*"; exit 1; }
info() { echo "[INFO] $*"; }

cleanup() {
	if [ "${KEEP_STACK}" = true ]; then
		info "Keeping the stack running (--keep). Address: ${BASE_URL}"
		return 0
	fi
	info "Removing the test stack..."
	${COMPOSE} down -v --remove-orphans 2>/dev/null || true
}
trap cleanup EXIT

info "Building and starting the stack..."
export TEST_HTTP_PORT
${COMPOSE} up -d ${BUILD}

info "Waiting for the web part to be healthy..."
for i in $(seq 1 60); do
	if ${COMPOSE} ps web 2>/dev/null | grep -q "(healthy)"; then
		pass "web is healthy"
		break
	fi
	if [ "$i" -eq 60 ]; then
		${COMPOSE} logs --tail 50 web
		fail "web did not become healthy in time"
	fi
	sleep 5
done

WP="${COMPOSE} exec -T web"

WEB_USER=$(${WP} whoami | tr -d '[:space:]')
[ "${WEB_USER}" = "www-data" ] || fail "web runs as '${WEB_USER}', expected www-data"
pass "web runs as www-data"

info "Installing WordPress..."
if ! ${WP} wp core is-installed 2>/dev/null; then
	${WP} wp core install \
		--url="${BASE_URL}" \
		--title="StacksteadPress Smoke Test" \
		--admin_user=admin \
		--admin_password='SmokeTestAdmin123!' \
		--admin_email=smoke@test.local \
		--skip-email
fi
pass "WordPress installed"

info "First visits turn the cache plugins on..."
curl -fsS "${BASE_URL}/" >/dev/null || fail "The first visit failed"
sleep 2
curl -fsS "${BASE_URL}/" >/dev/null || true

${WP} test -f /var/www/html/wp-content/mu-plugins/stacksteadpress-cache-bootstrap.php
${WP} test -f /var/www/html/wp-content/mu-plugins/stacksteadpress-migration-fixer.php
pass "StacksteadPress mu-plugins present"

${WP} wp plugin is-active redis-cache
${WP} wp plugin is-active millicache
pass "Both cache plugins are active"

info "Checking the cache settings wp-config.php loads..."
${WP} grep -q "BEGIN STACKSTEADPRESS CORE" /var/www/html/wp-config.php || fail "wp-config.php has no StacksteadPress block"
${WP} wp eval 'echo WP_REDIS_HOST, " ", MC_STORAGE_HOST, " ", MC_STORAGE_DB, " ", var_export(WP_CACHE, true), " ", var_export(DISABLE_WP_CRON, true), " ", var_export(DISALLOW_FILE_EDIT, true);' \
	| grep -q "^redis redis 1 true true true$" || fail "The cache, cron or file-editor constants are not as expected"
pass "Cache, cron and file-editor constants are set"

${WP} wp redis status | grep -qi "Status: Connected" || fail "wp redis status is not connected"
pass "wp redis status: connected"

${WP} wp millicache test
MILLI_STATUS="$(${WP} wp millicache status 2>&1)"
echo "${MILLI_STATUS}"
echo "${MILLI_STATUS}" | grep -qiE "storage[[:space:]]+connected" || fail "MilliCache storage is not connected"
pass "MilliCache storage connected"

info "Checking a repeat anonymous visit comes from the page cache..."
${WP} wp config set MC_CACHE_DEBUG true --raw >/dev/null
${WP} wp millicache clear >/dev/null 2>&1 || true
curl -fsS "${BASE_URL}/" >/dev/null
sleep 1
HIT=""
for i in 1 2 3; do
	HEADERS="$(curl -s -D - -o /dev/null "${BASE_URL}/")"
	if echo "${HEADERS}" | grep -qi "X-MilliCache-Status: hit"; then
		HIT=1
		break
	fi
	sleep 1
done
echo "${HEADERS}" | head -12
[ -n "${HIT}" ] || fail "MilliCache did not serve a repeat visit from its cache"
${WP} wp config delete MC_CACHE_DEBUG >/dev/null
pass "MilliCache page cache hit"

info "Checking blocked paths..."
for path in /wp-config.php /xmlrpc.php /wp-content/uploads/x.php /.env /wp-includes/version.php; do
	code=$(curl -s -o /dev/null -w '%{http_code}' "${BASE_URL}${path}")
	[ "${code}" = "403" ] || fail "${path} answered ${code}, expected 403"
done
pass "Blocked paths answer 403"

code=$(curl -s -o /dev/null -w '%{http_code}' "${BASE_URL}/.well-known/stacksteadpress-test")
[ "${code}" != "403" ] || fail "/.well-known/ is blocked; plugins answer domain checks there"
pass "/.well-known/ is reachable"

code=$(curl -s -o /dev/null -w '%{http_code}' "${BASE_URL}/wp-login.php")
[ "${code}" = "200" ] || fail "/wp-login.php answered ${code}, expected 200"
pass "wp-login.php answers"

info "Checking the worker..."
${COMPOSE} logs worker 2>/dev/null | grep -q "Worker started" || fail "The worker did not start"
WORKER_USER=$(${COMPOSE} exec -T worker whoami | tr -d '[:space:]')
[ "${WORKER_USER}" = "www-data" ] || fail "worker runs as '${WORKER_USER}', expected www-data"

info "Queuing a WP-Cron event for the worker..."
${WP} sh -c "printf '%s\n' '<?php' 'add_action( \"stacksteadpress_smoke_cron\", static function () { update_option( \"stacksteadpress_smoke_cron_ran\", \"yes\" ); } );' > /var/www/html/wp-content/mu-plugins/stacksteadpress-smoke-test.php"
${WP} wp cron event schedule stacksteadpress_smoke_cron now >/dev/null
CRON=""
for i in $(seq 1 24); do
	if [ "$(${WP} wp option get stacksteadpress_smoke_cron_ran 2>/dev/null | tr -d '[:space:]')" = "yes" ]; then
		CRON=1
		break
	fi
	sleep 5
done
[ -n "${CRON}" ] || { ${COMPOSE} logs --tail 20 worker; fail "The worker did not run the WP-Cron event"; }
pass "The worker runs WP-Cron"

# On Stackstead the worker is a scheduled part: one round, then it exits 0.
${COMPOSE} exec -T worker stacksteadpress-worker --once || fail "One round of the worker (--once) did not exit 0"
pass "One round of the worker exits 0, as a scheduled run"

info "Installing Action Scheduler to give the worker a queue..."
${WP} wp plugin install action-scheduler --activate >/dev/null
${WP} sh -c "printf '%s\n' 'add_action( \"stacksteadpress_smoke_action\", static function () { update_option( \"stacksteadpress_smoke_action_ran\", \"yes\" ); } );' >> /var/www/html/wp-content/mu-plugins/stacksteadpress-smoke-test.php"
ACTION_ID=$(${WP} wp action-scheduler action create stacksteadpress_smoke_action async --group=stacksteadpress-smoke | grep -o "[0-9][0-9]*" | head -1)
[ -n "${ACTION_ID}" ] || fail "Could not queue a test action"
STATUS=""
for i in $(seq 1 24); do
	STATUS=$(${WP} wp action-scheduler action get "${ACTION_ID}" --field=status 2>/dev/null | tr -d '[:space:]' || true)
	[ "${STATUS}" = "complete" ] && break
	sleep 5
done
[ "${STATUS}" = "complete" ] || { ${COMPOSE} logs --tail 20 worker; fail "Action ${ACTION_ID} was not completed (status: ${STATUS:-unknown})"; }
[ "$(${WP} wp option get stacksteadpress_smoke_action_ran 2>/dev/null | tr -d '[:space:]')" = "yes" ] || fail "The action's callback did not run"
${COMPOSE} logs worker 2>/dev/null | grep -q "Action Scheduler found" || fail "The worker did not report finding Action Scheduler"
pass "The worker completed an Action Scheduler action"

info "Forcing a busy queue: the worker must wait, not fail..."
${WP} sh -c "printf '%s\n' '<?php' 'add_filter( \"action_scheduler_queue_runner_concurrent_batches\", \"__return_zero\" );' > /var/www/html/wp-content/mu-plugins/stacksteadpress-smoke-busy.php"
BUSY=""
for i in $(seq 1 12); do
	if ${COMPOSE} logs worker 2>/dev/null | grep -q "Queue busy"; then
		BUSY=1
		break
	fi
	sleep 5
done
[ -n "${BUSY}" ] || { ${COMPOSE} logs --tail 20 worker; fail "The worker did not report a busy queue"; }
sleep 12
[ "$(${COMPOSE} logs worker 2>/dev/null | grep -c "Queue busy")" = "1" ] || fail "The worker reported the busy queue more than once"
if ${COMPOSE} logs worker 2>/dev/null | grep -q "Action Scheduler run failed"; then
	fail "The worker treated a busy queue as a failure"
fi
${WP} rm -f /var/www/html/wp-content/mu-plugins/stacksteadpress-smoke-busy.php
FREE=""
for i in $(seq 1 12); do
	if ${COMPOSE} logs worker 2>/dev/null | grep -q "Queue free again"; then
		FREE=1
		break
	fi
	sleep 5
done
[ -n "${FREE}" ] || fail "The worker did not resume once the queue was free"
${WP} rm -f /var/www/html/wp-content/mu-plugins/stacksteadpress-smoke-test.php
pass "The worker waits on a busy queue and resumes"

info "Checking the database dump..."
# The part dumps at start, before WordPress was installed here; that first
# dump shows it runs, and one made now must hold the tables.
STARTED=""
for i in $(seq 1 24); do
	if ${COMPOSE} logs mariadb-dump 2>/dev/null | grep -q "Dumped wordpress"; then
		STARTED=1
		break
	fi
	sleep 5
done
[ -n "${STARTED}" ] || { ${COMPOSE} logs --tail 20 mariadb-dump; fail "The dump part made no dump at start"; }
sleep 1
${COMPOSE} exec -T mariadb-dump stacksteadpress-db-dump --now || fail "A dump made with --now failed"
DUMP=$(${COMPOSE} exec -T mariadb-dump sh -c 'ls -1t /dumps/wordpress-*.sql.gz 2>/dev/null | head -n 1' | tr -d '[:space:]')
[ -n "${DUMP}" ] || fail "No dump was written"
${COMPOSE} exec -T mariadb-dump sh -c "gzip -dc '${DUMP}' | grep -q 'CREATE TABLE \`wp_options\`'" || fail "The dump has no wp_options table"
${COMPOSE} exec -T mariadb-dump sh -c "gzip -dc '${DUMP}' | tail -n 1 | grep -q -- '-- Dump completed'" || fail "The dump is incomplete"
${COMPOSE} exec -T mariadb-dump sh -c "ls -A /dumps | grep -q partial" && fail "A partial dump was left behind"
pass "The dump part wrote a complete dump: ${DUMP}"

info "Checking that the site address follows Stackstead's..."
# Stackstead's temporary address (sslip.io) moves to the site's own domain:
# WordPress's stored addresses and its links move with it, or wp-admin keeps
# sending the login to the old address and nobody can sign in.
OLD_URL="https://web-0d7fea.203-0-113-7.sslip.io"
NEW_URL="https://ssp.example.test"
${WP} wp option update home "${OLD_URL}" >/dev/null
${WP} wp option update siteurl "${OLD_URL}" >/dev/null
${WP} wp option delete stacksteadpress_public_url >/dev/null 2>&1 || true
POST_ID=$(${WP} wp post create --post_status=publish --post_title="Address" --post_content="<a href=\"${OLD_URL}/about/\">About</a>" --porcelain | tr -d '[:space:]')
# Page builders keep links JSON-escaped (https:\/\/host) in post meta.
ESC_OLD="${OLD_URL//\//\\/}"
${WP} wp post meta add "${POST_ID}" _smoke_builder_data "{\"url\":\"${ESC_OLD}\/about\/\"}" >/dev/null
# The options as the object cache holds them, as on a running site.
${WP} wp option get home >/dev/null
SA_OUT=$(${WP} env PUBLIC_URL="${NEW_URL}" stacksteadpress-site-address 2>&1) || fail "stacksteadpress-site-address failed"
echo "${SA_OUT}" | grep -qi "could not\|error" && { echo "${SA_OUT}"; fail "stacksteadpress-site-address reported an error"; }
[ "$(${WP} wp option get home | tr -d '[:space:]')" = "${NEW_URL}" ] || fail "home did not move from Stackstead's temporary address to its new one"
${WP} wp post meta get "${POST_ID}" _smoke_builder_data | grep -q 'ssp.example.test' || fail "A JSON-escaped link to the old address did not move"
[ "$(${WP} wp option get siteurl | tr -d '[:space:]')" = "${NEW_URL}" ] || fail "siteurl did not move from Stackstead's temporary address to its new one"
${WP} wp post get "${POST_ID}" --field=post_content | grep -q "${NEW_URL}/about/" || fail "A post's link to the old address did not move"
# The next move is from the address it set last, whatever it is.
NEXT_URL="https://www.example.test"
${WP} env PUBLIC_URL="${NEXT_URL}" stacksteadpress-site-address >/dev/null || fail "stacksteadpress-site-address failed"
[ "$(${WP} wp option get home | tr -d '[:space:]')" = "${NEXT_URL}" ] || fail "home did not move from the address set last"
# An address the owner set themselves is theirs: it stays.
${WP} wp option update home "https://own.example.test" >/dev/null
${WP} wp option update siteurl "https://own.example.test" >/dev/null
${WP} env PUBLIC_URL="${NEW_URL}" stacksteadpress-site-address >/dev/null || fail "stacksteadpress-site-address failed"
[ "$(${WP} wp option get home | tr -d '[:space:]')" = "https://own.example.test" ] || fail "An address the owner set was replaced"
${WP} wp post delete "${POST_ID}" --force >/dev/null
${WP} wp option update home "${BASE_URL}" >/dev/null
${WP} wp option update siteurl "${BASE_URL}" >/dev/null
pass "The site address follows Stackstead's, and an address the owner set stays"

info "Checking that a database replaced under the site clears the caches (#19)..."
# A plugin migrator (Migrate Guru and the like) writes the database directly:
# the object cache kept the fresh install's options and the site showed them.
${WP} wp eval 'exit( wp_using_ext_object_cache() ? 0 : 1 );' || fail "The object cache is not in use, so this check means nothing"
${WP} wp option get blogname >/dev/null # the cache holds the options and the database's mark
# Straight to the database, as a migrator writes it, never through the cache.
${WP} wp eval 'global $wpdb; $wpdb->query( "UPDATE {$wpdb->options} SET option_value = \x27Imported Site\x27 WHERE option_name = \x27blogname\x27" ); $wpdb->query( "DELETE FROM {$wpdb->options} WHERE option_name = \x27stacksteadpress_db_mark\x27" ); exit( $wpdb->last_error ? 1 : 0 );' \
	|| fail "Could not change the database behind the cache"
sleep 31 # past the 30 seconds a check of the mark is trusted
${WP} wp option get blogname >/dev/null # this load notices the swap and clears the caches
NAME=$(${WP} wp option get blogname | tr -d '\r')
[ "${NAME}" = "Imported Site" ] || fail "After the database was replaced, the site still shows the cached name (${NAME})"
${WP} test -f /var/www/html/stacksteadpress-migration-pending.txt || fail "The full clean-up was not asked for"
${WP} grep -q "database was replaced under the site" /var/www/html/wp-content/stacksteadpress-migration-fixer.log || fail "The swap was not logged"
${WP} rm -f /var/www/html/stacksteadpress-migration-pending.txt
${WP} wp option update blogname "StacksteadPress Smoke Test" >/dev/null
pass "A database replaced under the site clears the object cache and MilliCache"

info "Stopping the database: a worker round must fail, not pass quietly..."
# Last, as the looping worker logs failures while the database is down.
${COMPOSE} stop mariadb >/dev/null 2>&1
if ${COMPOSE} exec -T worker stacksteadpress-worker --once >/dev/null 2>&1; then
	fail "A worker round with the database down exited 0"
fi
${COMPOSE} start mariadb >/dev/null 2>&1
BACK=""
for i in $(seq 1 30); do
	if ${COMPOSE} exec -T worker stacksteadpress-worker --once >/dev/null 2>&1; then
		BACK=1
		break
	fi
	sleep 2
done
[ -n "${BACK}" ] || fail "The worker round did not pass again once the database was back"
pass "A worker round with the database down fails (exit 1), and passes once it is back"

echo ""
echo "=============================================="
echo "  ALL SMOKE TESTS PASSED"
echo "  Site:     ${BASE_URL}"
echo "  WP Admin: ${BASE_URL}/wp-admin"
echo "=============================================="
