<?php
/**
 * StacksteadPress — wp-config settings read at every request
 *
 * wp-config.php loads this file from a block the entrypoint keeps there
 * ("BEGIN STACKSTEADPRESS CORE"). It sets the cache and cron constants from
 * the part's variables, so they follow the variables on every deploy and
 * never have to be edited in wp-config.php. A constant already defined (by
 * wp-config.php itself, or by WORDPRESS_CONFIG_EXTRA) is left as it is.
 *
 * Redis: a Redis managed by Stackstead gives the app REDIS_URL, with a
 * password. Without it, Redis is the part named "redis" with no password.
 *
 * @package StacksteadPress
 * @since   1.0.0
 */

( static function () {
	$redis = array(
		'host'     => 'redis',
		'port'     => 6379,
		'password' => '',
	);

	$url = getenv( 'REDIS_URL' );
	if ( is_string( $url ) && '' !== $url ) {
		$parts = parse_url( $url );
		if ( is_array( $parts ) && ! empty( $parts['host'] ) ) {
			$redis['host']     = $parts['host'];
			$redis['port']     = isset( $parts['port'] ) ? (int) $parts['port'] : 6379;
			$redis['password'] = isset( $parts['pass'] ) ? rawurldecode( $parts['pass'] ) : '';
		}
	}

	$set = static function ( $name, $value ) {
		if ( ! defined( $name ) ) {
			define( $name, $value );
		}
	};

	// Redis Object Cache uses database 0, MilliCache's page cache database 1.
	$set( 'WP_REDIS_HOST', $redis['host'] );
	$set( 'WP_REDIS_PORT', $redis['port'] );
	$set( 'WP_REDIS_DATABASE', 0 );
	$set( 'MC_STORAGE_HOST', $redis['host'] );
	$set( 'MC_STORAGE_PORT', $redis['port'] );
	$set( 'MC_STORAGE_DB', 1 );
	if ( '' !== $redis['password'] ) {
		$set( 'WP_REDIS_PASSWORD', $redis['password'] );
		$set( 'MC_STORAGE_PASSWORD', $redis['password'] );
	}

	// MilliCache's page cache needs advanced-cache.php loaded.
	$set( 'WP_CACHE', true );

	// The worker part runs WP-Cron; WordPress must not start it on page loads.
	$set( 'DISABLE_WP_CRON', true );

	// The dashboard's plugin and theme code editors are off unless
	// WORDPRESS_DISALLOW_FILE_EDIT is false, 0, no or off.
	$edit = strtolower( (string) getenv( 'WORDPRESS_DISALLOW_FILE_EDIT' ) );
	$set( 'DISALLOW_FILE_EDIT', ! in_array( $edit, array( 'false', '0', 'no', 'off' ), true ) );
} )();
