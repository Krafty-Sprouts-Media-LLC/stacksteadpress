<?php
/**
 * Plugin Name: StacksteadPress Cache Bootstrap
 * Plugin URI:  https://github.com/Krafty-Sprouts-Media-LLC/StacksteadPress
 * Description: Must-use plugin for StacksteadPress. WordPress stack for
 *              Stackstead, by Krafty Sprouts Media. Activates Redis Object Cache
 *              and MilliCache on the first web request after WordPress
 *              installation, so caching works without a manual redeploy.
 * Version:     1.2.0
 * Author:      Krafty Sprouts Media LLC
 * Author URI:  https://kraftysprouts.media
 *
 * @package    StacksteadPress
 * @subpackage CacheBootstrap
 * @since      1.8.0
 */

defined( 'ABSPATH' ) || exit;

/**
 * Transient that stops more than one WP-CLI drop-in repair per 5 minutes.
 *
 * @since 1.2.0
 */
const STACKSTEADPRESS_CACHE_BOOTSTRAP_LOCK = 'stacksteadpress_cache_bootstrap_lock';

/**
 * Whether WordPress Network Setup is in progress (multisite allowed, not yet installed).
 *
 * The stack entrypoint sets WP_ALLOW_MULTISITE before the network exists. Cache plugins
 * must stay deactivated until Network Setup completes — WordPress requires this.
 *
 * @since 1.1.0
 * @return bool
 */
function stacksteadpress_cache_bootstrap_is_network_setup_pending() {
	if ( ! defined( 'WP_ALLOW_MULTISITE' ) || ! WP_ALLOW_MULTISITE ) {
		return false;
	}

	if ( defined( 'MULTISITE' ) && MULTISITE ) {
		return false;
	}

	return true;
}

/**
 * Bootstrap cache plugins if installed but not yet active, and restore their
 * drop-ins (object-cache.php, advanced-cache.php) through WP-CLI when missing.
 *
 * Complements the container entrypoint WP-CLI bootstrap — this fires on the
 * first HTTP request after the WordPress setup wizard completes.
 *
 * @since 1.0.0
 * @return void
 */
function stacksteadpress_cache_bootstrap_run() {
	static $ran = false;

	if ( $ran ) {
		return;
	}

	// WP-CLI loads WordPress in CLI context — skip to avoid side effects during install/commands.
	if ( defined( 'WP_CLI' ) && WP_CLI ) {
		return;
	}

	$ran = true;

	// Not before WordPress is set up and its database answers: on the setup
	// screens, or with no database, active_plugins is not a list and
	// activate_plugin() ends the request with a fatal error (1.1.2).
	if ( defined( 'WP_SETUP_CONFIG' ) || wp_installing() || ! is_array( get_option( 'active_plugins', array() ) ) || ! is_blog_installed() ) {
		return;
	}

	if ( stacksteadpress_cache_bootstrap_is_network_setup_pending() ) {
		return;
	}

	if ( ! function_exists( 'is_plugin_active' ) ) {
		require_once ABSPATH . 'wp-admin/includes/plugin.php';
	}

	$redis_plugin      = 'redis-cache/redis-cache.php';
	$millicache_plugin = 'millicache/millicache.php';

	$has_redis      = file_exists( WP_PLUGIN_DIR . '/redis-cache/redis-cache.php' );
	$has_millicache = file_exists( WP_PLUGIN_DIR . '/millicache/millicache.php' );

	if ( $has_redis && ! is_plugin_active( $redis_plugin ) ) {
		activate_plugin( $redis_plugin );
	}

	if ( $has_millicache && ! is_plugin_active( $millicache_plugin ) ) {
		activate_plugin( $millicache_plugin );
	}

	// Each WP-CLI call boots a whole second WordPress, so only shell out when
	// a drop-in is actually missing — not on every request.
	$commands = array();

	if ( $has_redis && ! file_exists( WP_CONTENT_DIR . '/object-cache.php' ) ) {
		$commands[] = 'redis enable';
	}

	if ( $has_millicache && ! file_exists( WP_CONTENT_DIR . '/advanced-cache.php' ) ) {
		$commands[] = 'millicache drop';
	}

	if ( empty( $commands ) || ! function_exists( 'exec' ) ) {
		return;
	}

	// One attempt per lock window: concurrent requests on a cold site would
	// otherwise each start their own WP-CLI, and a command that keeps failing
	// would run again on every request.
	if ( get_transient( STACKSTEADPRESS_CACHE_BOOTSTRAP_LOCK ) ) {
		return;
	}

	set_transient( STACKSTEADPRESS_CACHE_BOOTSTRAP_LOCK, time(), 5 * MINUTE_IN_SECONDS );

	$wp_path = escapeshellarg( ABSPATH );

	foreach ( $commands as $command ) {
		@exec( "wp {$command} --allow-root --path={$wp_path} 2>/dev/null" );
	}
}

add_action( 'plugins_loaded', 'stacksteadpress_cache_bootstrap_run', 1 );
