<?php
/**
 * Plugin Name: StacksteadPress Migration Fixer
 * Plugin URI:  https://github.com/Krafty-Sprouts-Media-LLC/StacksteadPress
 * Description: Must-use plugin for StacksteadPress. WordPress stack for
 *              Stackstead, by Krafty Sprouts Media. Automatically runs
 *              WordPress-level post-migration cleanup after a migration tool
 *              (e.g. Migrate Guru) completes. Handles permalink flushing,
 *              Redis cache reconnection, migration artefact removal, and
 *              domain correction. Fires only when a migration completion
 *              marker is detected — zero overhead on normal requests.
 * Version:     1.4.0
 * Author:      Krafty Sprouts Media LLC
 * Author URI:  https://kraftysprouts.media
 *
 * This file is automatically deployed to wp-content/mu-plugins/ by the
 * WordPress container entrypoint on every container start, ensuring it
 * survives migration tool overwrites of wp-content.
 *
 * @package    StacksteadPress
 * @subpackage MigrationFixer
 * @since      1.7.0
 */

// Prevent direct file access.
defined( 'ABSPATH' ) || exit;

/**
 * StacksteadPress_Migration_Fixer
 *
 * Hooks into WordPress init to detect and handle post-migration state.
 * All actions are gated behind a marker file check so there is zero
 * performance impact on normal (non-migration) requests.
 */
class StacksteadPress_Migration_Fixer {

	/**
	 * Marker file written by the migration tool (or our entrypoint) to
	 * signal that a migration just completed and cleanup is needed.
	 * Path relative to ABSPATH.
	 *
	 * @since 1.0.0
	 * @var string
	 */
	const MARKER_FILE = 'stacksteadpress-migration-pending.txt';

	/**
	 * The option that names this database, and the object cache group that
	 * remembers which database the cache was filled from (#19). A plugin
	 * migrator (Migrate Guru, All-in-One WP Migration, Duplicator) writes
	 * the database directly: the imported options carry no mark, or the
	 * source site's, while the cache still holds the old one.
	 *
	 * @since 1.4.0
	 * @var string
	 */
	const DB_MARK = 'stacksteadpress_db_mark';

	/**
	 * How long, in seconds, a check of the database's mark is trusted: at
	 * most one small query each 30 seconds, not one each request.
	 *
	 * @since 1.4.0
	 * @var int
	 */
	const DB_MARK_TTL = 30;

	/**
	 * Log file for recording what was fixed.
	 * Stored in wp-content so it persists across container restarts.
	 *
	 * @since 1.0.0
	 * @var string
	 */
	const LOG_FILE = WP_CONTENT_DIR . '/stacksteadpress-migration-fixer.log';

	/**
	 * Stack-native cache plugins — always kept active on this stack.
	 *
	 * @since 1.1.0
	 * @var array
	 */
	const STACK_CACHE_PLUGINS = array(
		'redis-cache/redis-cache.php',
		'millicache/millicache.php',
	);

	/**
	 * Third-party cache plugins migrated from the source host.
	 * Deactivated on destination — Redis Object Cache + MilliCache replace them.
	 *
	 * @since 1.1.0
	 * @var array
	 */
	const CONFLICTING_CACHE_PLUGINS = array(
		'wp-super-cache/wp-cache.php',
		'w3-total-cache/w3-total-cache.php',
		'wp-rocket/wp-rocket.php',
		'litespeed-cache/litespeed-cache.php',
		'wp-fastest-cache/wpFastestCache.php',
		'hummingbird-performance/wp-hummingbird.php',
		'wp-optimize/wp-optimize.php',
		'comet-cache/comet-cache.php',
		'cache-enabler/cache-enabler.php',
		'swift-performance-lite/performance.php',
		'breeze/breeze.php',
		'sg-cachepress/sg-cachepress.php',
		'nginx-helper/nginx-helper.php',
		'powered-by-cache/pbc.php',
		'hyper-cache/plugin.php',
		'gator-cache/gator-cache.php',
		'wp-cloudflare-page-cache/wp-cloudflare-page-cache.php',
	);

	/**
	 * Plugins that must not be re-activated after migration cleanup.
	 *
	 * @since 1.1.0
	 * @var array
	 */
	const SKIP_PLUGINS = array(
		'migrate-guru/migrateguru.php',
	);

	/**
	 * Boot the fixer — called once per request via mu-plugin auto-load.
	 * Only registers hooks if the migration marker file is present.
	 *
	 * @since 1.0.0
	 * @return void
	 */
	public static function init() {
		self::watch_database();

		$marker = ABSPATH . self::MARKER_FILE;

		if ( ! file_exists( $marker ) ) {
			return;
		}

		if ( self::is_internal_request() ) {
			return;
		}

		add_action( 'init', array( __CLASS__, 'run_post_migration_cleanup' ), 1 );
	}

	/**
	 * Determine whether the current request came from an internal container path.
	 *
	 * @since 1.14.2
	 * @return bool
	 */
	private static function is_internal_request() {
		if ( function_exists( 'wp_doing_cron' ) && wp_doing_cron() ) {
			return true;
		}

		if ( defined( 'DOING_CRON' ) && DOING_CRON ) {
			return true;
		}

		$host = self::get_request_host();

		if ( '' === $host ) {
			return true;
		}

		$internal_hosts = array(
			'web',
			'nginx',
			'wordpress',
			'localhost',
		);

		if ( in_array( $host, $internal_hosts, true ) ) {
			return true;
		}

		if ( filter_var( $host, FILTER_VALIDATE_IP ) ) {
			return true;
		}

		return false === strpos( $host, '.' );
	}

	/**
	 * Get the normalized HTTP host from the current request.
	 *
	 * @since 1.14.2
	 * @return string
	 */
	private static function get_request_host() {
		$host = strtolower( trim( sanitize_text_field( wp_unslash( $_SERVER['HTTP_HOST'] ?? '' ) ) ) );

		if ( '' === $host ) {
			return '';
		}

		$host = preg_replace( '/:\d+$/', '', $host );

		return is_string( $host ) ? $host : '';
	}

	/**
	 * Notices a database replaced under the running site (#19): the persistent
	 * object cache remembers the mark of the database it was filled from, and
	 * the database itself now holds none, or another. Then the object cache
	 * and MilliCache's pages are cleared at once, so the imported site shows
	 * instead of the fresh install's cached options and pages, and the marker
	 * file is written, so the next web request runs the full clean-up.
	 *
	 * It runs on every load, web or WP-CLI: the worker loads WordPress each
	 * minute, so an import is noticed within a minute even while MilliCache
	 * serves every page. With no persistent object cache it does nothing.
	 *
	 * @since 1.4.0
	 * @return void
	 */
	public static function watch_database() {
		global $wpdb;

		if ( ! function_exists( 'wp_using_ext_object_cache' ) || ! wp_using_ext_object_cache() || ! isset( $wpdb ) ) {
			return;
		}
		if ( false !== wp_cache_get( 'checked', self::DB_MARK ) ) {
			return;
		}

		$remembered = wp_cache_get( 'mark', self::DB_MARK );
		$stored     = $wpdb->get_var(
			$wpdb->prepare( "SELECT option_value FROM {$wpdb->options} WHERE option_name = %s LIMIT 1", self::DB_MARK )
		);
		if ( null === $stored && '' !== (string) $wpdb->last_error ) {
			return; // The database could not be asked: nothing is concluded.
		}

		if ( null === $stored || '' === $stored ) {
			$stored = bin2hex( random_bytes( 12 ) );
			$wpdb->query(
				$wpdb->prepare(
					"INSERT INTO {$wpdb->options} (option_name, option_value, autoload) VALUES (%s, %s, 'off')
					ON DUPLICATE KEY UPDATE option_value = VALUES(option_value)",
					self::DB_MARK,
					$stored
				)
			);
		}

		if ( false !== $remembered && $remembered !== $stored ) {
			self::clear_caches_after_swap();
		}

		wp_cache_set( 'mark', $stored, self::DB_MARK );
		wp_cache_set( 'checked', 1, self::DB_MARK, self::DB_MARK_TTL );
	}

	/**
	 * Clears the object cache and MilliCache's pages, and asks for the full
	 * clean-up on the next web request.
	 *
	 * @since 1.4.0
	 * @return void
	 */
	private static function clear_caches_after_swap() {
		if ( function_exists( 'wp_cache_flush' ) ) {
			wp_cache_flush();
		}
		// Must-use plugins load before MilliCache: its pages are cleared once
		// everything has loaded.
		$clear_pages = static function () {
			if ( function_exists( 'millicache_clear_cache_by_site_ids' ) ) {
				millicache_clear_cache_by_site_ids();
			}
		};
		if ( did_action( 'wp_loaded' ) ) {
			$clear_pages();
		} else {
			add_action( 'wp_loaded', $clear_pages );
		}

		$marker = ABSPATH . self::MARKER_FILE;
		if ( ! file_exists( $marker ) ) {
			@touch( $marker ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged -- a read-only site still has its caches cleared.
		}

		$line = '[' . gmdate( 'Y-m-d H:i:s' ) . '] StacksteadPress Migration Fixer — the database was replaced under the site (an import?): the object cache and MilliCache were cleared.';
		@file_put_contents( self::LOG_FILE, $line . PHP_EOL, FILE_APPEND | LOCK_EX ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
	}

	/**
	 * Execute all post-migration cleanup tasks.
	 *
	 * @since 1.0.0
	 * @return void
	 */
	public static function run_post_migration_cleanup() {
		if ( ! function_exists( 'is_plugin_active' ) ) {
			require_once ABSPATH . 'wp-admin/includes/plugin.php';
		}

		$log   = array();
		$log[] = '[' . gmdate( 'Y-m-d H:i:s' ) . '] StacksteadPress Migration Fixer — post-migration cleanup started.';

		self::flush_object_cache( $log );
		self::deactivate_conflicting_cache_plugins( $log );
		self::reconcile_cache_drop_ins( $log );
		self::fix_site_urls( $log );
		self::restore_plugins_from_database( $log );
		self::restore_theme_from_database( $log );
		self::ensure_stack_cache_plugins( $log );
		self::remove_migration_artefacts( $log );
		self::deactivate_migrate_guru( $log );

		flush_rewrite_rules( true );
		$log[] = '  ✅ Rewrite rules flushed.';

		self::flush_object_cache( $log );

		$marker = ABSPATH . self::MARKER_FILE;
		if ( file_exists( $marker ) ) {
			unlink( $marker );
			$log[] = '  ✅ Migration marker removed.';
		}

		$log[] = '[' . gmdate( 'Y-m-d H:i:s' ) . '] StacksteadPress Migration Fixer — cleanup complete.';
		$log[] = str_repeat( '-', 60 );

		file_put_contents( self::LOG_FILE, implode( PHP_EOL, $log ) . PHP_EOL, FILE_APPEND | LOCK_EX );
	}

	/**
	 * Flush WordPress object cache and delete hot option keys.
	 *
	 * @since 1.1.0
	 * @param array $log Log lines (by reference).
	 * @return void
	 */
	private static function flush_object_cache( array &$log ) {
		if ( function_exists( 'wp_cache_flush' ) ) {
			wp_cache_flush();
		}
		// MilliCache keeps its pages in a Redis database of its own, which
		// wp_cache_flush() does not reach (#19).
		if ( function_exists( 'millicache_clear_cache_by_site_ids' ) ) {
			millicache_clear_cache_by_site_ids();
			$log[] = '  ✅ MilliCache pages cleared.';
		}

		wp_cache_delete( 'alloptions', 'options' );
		wp_cache_delete( 'active_plugins', 'options' );
		wp_cache_delete( 'template', 'options' );
		wp_cache_delete( 'stylesheet', 'options' );
		wp_cache_delete( 'siteurl', 'options' );
		wp_cache_delete( 'home', 'options' );

		$log[] = '  ✅ Object cache flushed (stale install state cleared).';
	}

	/**
	 * Deactivate third-party cache plugins — stack uses Redis + MilliCache only.
	 *
	 * @since 1.1.0
	 * @param array $log Log lines (by reference).
	 * @return void
	 */
	private static function deactivate_conflicting_cache_plugins( array &$log ) {
		$deactivated = 0;

		foreach ( self::CONFLICTING_CACHE_PLUGINS as $plugin ) {
			$plugin_path = WP_PLUGIN_DIR . '/' . dirname( $plugin ) . '/' . basename( $plugin );

			if ( ! file_exists( $plugin_path ) ) {
				continue;
			}

			if ( is_plugin_active( $plugin ) ) {
				deactivate_plugins( $plugin, true );
				$log[] = '  ✅ Deactivated conflicting cache plugin: ' . $plugin;
				++$deactivated;
			}
		}

		if ( 0 === $deactivated ) {
			$log[] = '  — No conflicting cache plugins were active.';
		}
	}

	/**
	 * Remove drop-ins left by third-party cache plugins so stack plugins can own them.
	 *
	 * @since 1.1.0
	 * @param array $log Log lines (by reference).
	 * @return void
	 */
	private static function reconcile_cache_drop_ins( array &$log ) {
		$object_cache = WP_CONTENT_DIR . '/object-cache.php';

		if ( file_exists( $object_cache ) && ! self::drop_in_belongs_to_stack( $object_cache, 'object' ) ) {
			unlink( $object_cache );
			$log[] = '  ✅ Removed foreign object-cache.php drop-in (Redis Object Cache will replace it).';
		}

		$advanced_cache = WP_CONTENT_DIR . '/advanced-cache.php';

		if ( file_exists( $advanced_cache ) && ! self::drop_in_belongs_to_stack( $advanced_cache, 'advanced' ) ) {
			unlink( $advanced_cache );
			$log[] = '  ✅ Removed foreign advanced-cache.php drop-in (MilliCache will replace it).';
		}
	}

	/**
	 * Check whether a drop-in file belongs to the stack cache plugins.
	 *
	 * @since 1.1.0
	 * @param string $file_path Absolute path to drop-in.
	 * @param string $type      Drop-in type: object|advanced.
	 * @return bool
	 */
	private static function drop_in_belongs_to_stack( $file_path, $type ) {
		$contents = file_get_contents( $file_path );

		if ( false === $contents ) {
			return false;
		}

		if ( 'object' === $type ) {
			return ( false !== stripos( $contents, 'redis-cache' ) || false !== stripos( $contents, 'Redis Object Cache' ) );
		}

		return ( false !== stripos( $contents, 'millicache' ) || false !== stripos( $contents, 'MilliCache' ) );
	}

	/**
	 * Align siteurl/home with the domain Stackstead is serving.
	 * Full URL replacement in post content and plugin data is left to WP-CLI or a plugin.
	 *
	 * @since 1.1.0
	 * @param array $log Log lines (by reference).
	 * @return void
	 */
	private static function fix_site_urls( array &$log ) {
		$current_host = self::get_request_host();
		$protocol     = is_ssl() ? 'https' : 'http';
		$current_url  = $current_host ? $protocol . '://' . $current_host : '';
		$stored_url   = self::get_option_from_database( 'siteurl' );

		if ( $stored_url && $current_url && $stored_url !== $current_url ) {
			update_option( 'siteurl', $current_url );
			update_option( 'home', $current_url );
			$log[] = "  ✅ siteurl/home updated: {$stored_url} → {$current_url}";
		} else {
			$log[] = "  — siteurl already correct: {$stored_url}";
		}

		$log[] = '  — For URLs in content/widgets/plugins run: wp search-replace (see docs/guide.md in the StacksteadPress repository).';
	}

	/**
	 * Re-activate plugins recorded in the migrated database.
	 *
	 * @since 1.1.0
	 * @param array $log Log lines (by reference).
	 * @return void
	 */
	private static function restore_plugins_from_database( array &$log ) {
		$active_plugins = self::get_option_from_database( 'active_plugins' );

		if ( ! is_array( $active_plugins ) || empty( $active_plugins ) ) {
			$log[] = '  — No active_plugins list found in database.';
			return;
		}

		$skip_plugins = array_merge( self::SKIP_PLUGINS, self::CONFLICTING_CACHE_PLUGINS, self::STACK_CACHE_PLUGINS );
		$activated    = 0;
		$skipped      = 0;

		foreach ( $active_plugins as $plugin ) {
			if ( in_array( $plugin, $skip_plugins, true ) ) {
				++$skipped;
				continue;
			}

			$plugin_file = WP_PLUGIN_DIR . '/' . $plugin;

			if ( ! file_exists( $plugin_file ) ) {
				$log[] = '  ⚠️  Plugin file missing, skipped: ' . $plugin;
				continue;
			}

			if ( ! is_plugin_active( $plugin ) ) {
				$result = activate_plugin( $plugin, '', false, true );

				if ( is_wp_error( $result ) ) {
					$log[] = '  ⚠️  Could not activate ' . $plugin . ': ' . $result->get_error_message();
					continue;
				}

				$log[] = '  ✅ Re-activated plugin: ' . $plugin;
				++$activated;
			}
		}

		$log[] = "  — Plugin restore summary: {$activated} activated, {$skipped} skipped (migration/cache/stack).";
	}

	/**
	 * Activate the theme stored in the migrated database (not stale Redis / default theme).
	 *
	 * @since 1.1.0
	 * @param array $log Log lines (by reference).
	 * @return void
	 */
	private static function restore_theme_from_database( array &$log ) {
		$stylesheet = self::get_option_from_database( 'stylesheet' );
		$template   = self::get_option_from_database( 'template' );

		if ( empty( $stylesheet ) ) {
			$log[] = '  — No stylesheet option in database; theme restore skipped.';
			return;
		}

		$theme_path = WP_CONTENT_DIR . '/themes/' . $stylesheet;

		if ( ! is_dir( $theme_path ) ) {
			$log[] = '  ⚠️  Theme directory missing: ' . $stylesheet;
			return;
		}

		$current_stylesheet = get_option( 'stylesheet' );

		if ( $current_stylesheet !== $stylesheet ) {
			switch_theme( $stylesheet );
			$log[] = "  ✅ Theme activated from database: {$current_stylesheet} → {$stylesheet} (template: {$template}).";
		} else {
			$log[] = '  — Theme already matches database: ' . $stylesheet;
		}
	}

	/**
	 * Ensure stack cache plugins are active and drop-ins are installed.
	 *
	 * @since 1.1.0
	 * @param array $log Log lines (by reference).
	 * @return void
	 */
	private static function ensure_stack_cache_plugins( array &$log ) {
		$redis_plugin      = 'redis-cache/redis-cache.php';
		$millicache_plugin = 'millicache/millicache.php';

		if ( file_exists( WP_PLUGIN_DIR . '/redis-cache/redis-cache.php' ) ) {
			if ( ! is_plugin_active( $redis_plugin ) ) {
				activate_plugin( $redis_plugin );
				$log[] = '  ✅ Redis Object Cache plugin activated.';
			} else {
				$log[] = '  — Redis Object Cache already active.';
			}
		}

		if ( file_exists( WP_PLUGIN_DIR . '/millicache/millicache.php' ) ) {
			if ( ! is_plugin_active( $millicache_plugin ) ) {
				activate_plugin( $millicache_plugin );
				$log[] = '  ✅ MilliCache plugin activated.';
			} else {
				$log[] = '  — MilliCache already active.';
			}
		}

		if ( function_exists( 'exec' ) ) {
			$wp_path = escapeshellarg( ABSPATH );
			@exec( "wp redis enable --allow-root --path={$wp_path} 2>/dev/null" );
			@exec( "wp millicache drop --allow-root --path={$wp_path} 2>/dev/null" );
			$log[] = '  ✅ Redis/MilliCache drop-ins refreshed via WP-CLI.';
		}
	}

	/**
	 * Remove Migrate Guru receiver artefacts from the web root.
	 *
	 * @since 1.1.0
	 * @param array $log Log lines (by reference).
	 * @return void
	 */
	private static function remove_migration_artefacts( array &$log ) {
		$migration_scripts = array(
			ABSPATH . 'migrategurupull.php',
			ABSPATH . 'mg_storage',
		);

		foreach ( $migration_scripts as $path ) {
			if ( file_exists( $path ) ) {
				self::recursive_remove( $path );
				$log[] = '  ✅ Removed migration artefact: ' . basename( $path );
			}
		}
	}

	/**
	 * Deactivate Migrate Guru on the destination after migration completes.
	 *
	 * @since 1.1.0
	 * @param array $log Log lines (by reference).
	 * @return void
	 */
	private static function deactivate_migrate_guru( array &$log ) {
		if ( is_plugin_active( 'migrate-guru/migrateguru.php' ) ) {
			deactivate_plugins( 'migrate-guru/migrateguru.php' );
			$log[] = '  ✅ Migrate Guru deactivated on destination (no longer needed here).';
		}
	}

	/**
	 * Read a wp_options value directly from the database, bypassing object cache.
	 *
	 * @since 1.1.0
	 * @param string $option_name Option name.
	 * @return mixed
	 */
	private static function get_option_from_database( $option_name ) {
		global $wpdb;

		$value = $wpdb->get_var(
			$wpdb->prepare(
				"SELECT option_value FROM {$wpdb->options} WHERE option_name = %s LIMIT 1",
				$option_name
			)
		);

		return maybe_unserialize( $value );
	}

	/**
	 * Recursively remove a file or directory.
	 *
	 * @since 1.0.0
	 * @param string $path Absolute path to file or directory.
	 * @return void
	 */
	private static function recursive_remove( $path ) {
		if ( is_dir( $path ) ) {
			$items = array_diff( scandir( $path ), array( '.', '..' ) );
			foreach ( $items as $item ) {
				self::recursive_remove( $path . DIRECTORY_SEPARATOR . $item );
			}
			rmdir( $path );
		} elseif ( file_exists( $path ) ) {
			unlink( $path );
		}
	}
}

StacksteadPress_Migration_Fixer::init();
