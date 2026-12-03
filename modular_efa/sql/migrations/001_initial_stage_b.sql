-- EFA Migration 001: Stage B persistent profile, personal shelter stash, and item instances.
-- Target engine: MySQL 8.4+ (InnoDB, utf8mb4_unicode_ci).
-- Namespace: efa_* tables and efa_sp_* stored procedures (isolated from CM-SS13 tables).

CREATE TABLE IF NOT EXISTS efa_schema_migrations (
	version INT UNSIGNED NOT NULL PRIMARY KEY,
	name VARCHAR(128) NOT NULL,
	checksum CHAR(64) NULL,
	applied_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS efa_accounts (
	id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
	ckey VARCHAR(64) NOT NULL,
	active_mercenary_id BIGINT UNSIGNED NULL,
	created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
	updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
	UNIQUE KEY uq_efa_accounts_ckey (ckey)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS efa_mercenaries (
	id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
	account_id BIGINT UNSIGNED NOT NULL,
	generation INT UNSIGNED NOT NULL DEFAULT 1,
	display_name VARCHAR(64) NOT NULL,
	appearance_json JSON NULL,
	starter_kit_granted TINYINT(1) NOT NULL DEFAULT 0,
	is_active TINYINT(1) NOT NULL DEFAULT 1,
	created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
	updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
	KEY idx_efa_mercenaries_account_active (account_id, is_active),
	CONSTRAINT fk_efa_mercenaries_account
		FOREIGN KEY (account_id) REFERENCES efa_accounts(id)
		ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS efa_shelters (
	mercenary_id BIGINT UNSIGNED NOT NULL PRIMARY KEY,
	stash_width SMALLINT UNSIGNED NOT NULL DEFAULT 12,
	stash_height SMALLINT UNSIGNED NOT NULL DEFAULT 50,
	stash_version BIGINT UNSIGNED NOT NULL DEFAULT 1,
	updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
	CONSTRAINT fk_efa_shelters_mercenary
		FOREIGN KEY (mercenary_id) REFERENCES efa_mercenaries(id)
		ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS efa_item_instances (
	id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
	mercenary_id BIGINT UNSIGNED NOT NULL,
	type_id VARCHAR(64) NOT NULL,
	location_kind ENUM('stash', 'equipped', 'container') NOT NULL,
	parent_item_id BIGINT UNSIGNED NULL,
	equip_slot VARCHAR(32) NULL,
	grid_x SMALLINT UNSIGNED NULL,
	grid_y SMALLINT UNSIGNED NULL,
	rotated TINYINT(1) NOT NULL DEFAULT 0,
	quantity INT UNSIGNED NOT NULL DEFAULT 1,
	durability DECIMAL(10,2) NULL,
	max_durability DECIMAL(10,2) NULL,
	flea_eligible TINYINT(1) NOT NULL DEFAULT 0,
	meta_json JSON NULL,
	created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
	updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
	KEY idx_efa_items_mercenary_loc (mercenary_id, location_kind),
	KEY idx_efa_items_parent (parent_item_id),
	CONSTRAINT fk_efa_items_mercenary
		FOREIGN KEY (mercenary_id) REFERENCES efa_mercenaries(id)
		ON DELETE RESTRICT ON UPDATE RESTRICT,
	CONSTRAINT fk_efa_items_parent
		FOREIGN KEY (parent_item_id) REFERENCES efa_item_instances(id)
		ON DELETE RESTRICT ON UPDATE RESTRICT,
	CONSTRAINT chk_efa_item_single_location CHECK (
		(location_kind = 'stash' AND parent_item_id IS NULL AND equip_slot IS NULL AND grid_x IS NOT NULL AND grid_y IS NOT NULL)
		OR (location_kind = 'container' AND parent_item_id IS NOT NULL AND equip_slot IS NULL AND grid_x IS NOT NULL AND grid_y IS NOT NULL)
		OR (location_kind = 'equipped' AND parent_item_id IS NULL AND equip_slot IS NOT NULL AND grid_x IS NULL AND grid_y IS NULL)
	),
	CONSTRAINT chk_efa_item_quantity CHECK (quantity >= 1),
	CONSTRAINT chk_efa_item_rotated CHECK (rotated IN (0, 1)),
	CONSTRAINT chk_efa_item_flea CHECK (flea_eligible IN (0, 1))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS efa_idempotency_ops (
	op_key VARCHAR(64) NOT NULL PRIMARY KEY,
	mercenary_id BIGINT UNSIGNED NOT NULL,
	op_type VARCHAR(32) NOT NULL,
	status VARCHAR(16) NOT NULL,
	result_version BIGINT UNSIGNED NOT NULL,
	result_json JSON NULL,
	created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
	KEY idx_efa_ops_mercenary (mercenary_id),
	CONSTRAINT fk_efa_ops_mercenary
		FOREIGN KEY (mercenary_id) REFERENCES efa_mercenaries(id)
		ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

DROP PROCEDURE IF EXISTS efa_sp_ensure_profile;
DROP PROCEDURE IF EXISTS efa_sp_move_item;

DELIMITER $$

CREATE PROCEDURE efa_sp_ensure_profile(
	IN p_ckey VARCHAR(64),
	IN p_display_name VARCHAR(64)
)
BEGIN
	DECLARE v_account_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_merc_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_starter_granted TINYINT(1) DEFAULT 0;
	DECLARE v_stash_width SMALLINT UNSIGNED DEFAULT 12;
	DECLARE v_stash_height SMALLINT UNSIGNED DEFAULT 50;
	DECLARE v_stash_version BIGINT UNSIGNED DEFAULT 1;
	DECLARE v_display_name VARCHAR(64) DEFAULT p_display_name;
	DECLARE v_created_now TINYINT(1) DEFAULT 0;
	DECLARE v_backpack_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_rig_id BIGINT UNSIGNED DEFAULT NULL;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	INSERT IGNORE INTO efa_accounts (ckey) VALUES (p_ckey);

	SELECT id, active_mercenary_id
		INTO v_account_id, v_merc_id
		FROM efa_accounts
		WHERE ckey = p_ckey
		FOR UPDATE;

	IF v_merc_id IS NULL THEN
		INSERT INTO efa_mercenaries (account_id, generation, display_name, starter_kit_granted, is_active)
		VALUES (v_account_id, 1, p_display_name, 0, 1);

		SET v_merc_id = LAST_INSERT_ID();
		SET v_created_now = 1;

		UPDATE efa_accounts
			SET active_mercenary_id = v_merc_id
			WHERE id = v_account_id;

		INSERT INTO efa_shelters (mercenary_id, stash_width, stash_height, stash_version)
		VALUES (v_merc_id, 12, 50, 1);
	END IF;

	SELECT display_name, starter_kit_granted
		INTO v_display_name, v_starter_granted
		FROM efa_mercenaries
		WHERE id = v_merc_id
		FOR UPDATE;

	IF v_starter_granted = 0 THEN
		-- Starter kit (granted strictly once per mercenary generation):
		-- 1) Equipped 4x4 backpack with a distinguishable medkit (340/400) and a bandage inside.
		INSERT INTO efa_item_instances (
			mercenary_id, type_id, location_kind, equip_slot, quantity, flea_eligible
		) VALUES (
			v_merc_id, 'backpack_test_4x4', 'equipped', 'back', 1, 0
		);
		SET v_backpack_id = LAST_INSERT_ID();

		INSERT INTO efa_item_instances (
			mercenary_id, type_id, location_kind, parent_item_id, grid_x, grid_y, rotated, quantity, durability, max_durability, flea_eligible
		) VALUES (
			v_merc_id, 'medkit_ifak', 'container', v_backpack_id, 0, 0, 0, 1, 340.00, 400.00, 0
		);

		INSERT INTO efa_item_instances (
			mercenary_id, type_id, location_kind, parent_item_id, grid_x, grid_y, rotated, quantity, durability, max_durability, flea_eligible
		) VALUES (
			v_merc_id, 'bandage_basic', 'container', v_backpack_id, 1, 0, 0, 1, 2.00, 2.00, 0
		);

		-- 2) Filled 3x2 tactical rig stored in the stash at (0,0) containing bolts.
		INSERT INTO efa_item_instances (
			mercenary_id, type_id, location_kind, grid_x, grid_y, rotated, quantity, flea_eligible
		) VALUES (
			v_merc_id, 'rig_test_3x2', 'stash', 0, 0, 0, 1, 0
		);
		SET v_rig_id = LAST_INSERT_ID();

		INSERT INTO efa_item_instances (
			mercenary_id, type_id, location_kind, parent_item_id, grid_x, grid_y, rotated, quantity, flea_eligible
		) VALUES (
			v_merc_id, 'bolts_pack', 'container', v_rig_id, 0, 0, 0, 3, 0
		);

		-- 3) Spare empty 4x4 backpack in the stash at (3,0) for nested-backpack testing.
		INSERT INTO efa_item_instances (
			mercenary_id, type_id, location_kind, grid_x, grid_y, rotated, quantity, flea_eligible
		) VALUES (
			v_merc_id, 'backpack_test_4x4', 'stash', 3, 0, 0, 1, 0
		);

		UPDATE efa_mercenaries
			SET starter_kit_granted = 1
			WHERE id = v_merc_id;
	END IF;

	SELECT stash_width, stash_height, stash_version
		INTO v_stash_width, v_stash_height, v_stash_version
		FROM efa_shelters
		WHERE mercenary_id = v_merc_id;

	COMMIT;

	SELECT
		v_account_id AS account_id,
		v_merc_id AS mercenary_id,
		v_display_name AS display_name,
		v_stash_width AS stash_width,
		v_stash_height AS stash_height,
		v_stash_version AS stash_version,
		v_created_now AS created_now;
END$$

CREATE PROCEDURE efa_sp_move_item(
	IN p_op_key VARCHAR(64),
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_expected_version BIGINT UNSIGNED,
	IN p_item_id BIGINT UNSIGNED,
	IN p_location_kind VARCHAR(16),
	IN p_parent_item_id BIGINT UNSIGNED,
	IN p_equip_slot VARCHAR(32),
	IN p_grid_x SMALLINT,
	IN p_grid_y SMALLINT,
	IN p_rotated TINYINT,
	IN p_simulate_fail TINYINT
)
proc_body: BEGIN
	DECLARE v_current_version BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_new_version BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_existing_version BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_item_exists INT DEFAULT 0;
	DECLARE v_parent_exists INT DEFAULT 0;
	DECLARE v_cycle_found INT DEFAULT 0;
	DECLARE v_slot_occupied INT DEFAULT 0;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	-- Idempotent replay check: if this op_key already committed, return its recorded version.
	IF p_op_key IS NOT NULL AND p_op_key <> '' THEN
		SELECT result_version
			INTO v_existing_version
			FROM efa_idempotency_ops
			WHERE op_key = p_op_key AND mercenary_id = p_mercenary_id
			FOR UPDATE;

		IF v_existing_version IS NOT NULL THEN
			COMMIT;
			SELECT 'ok' AS result_code, v_existing_version AS stash_version, 1 AS replayed;
			LEAVE proc_body;
		END IF;
	END IF;

	-- Lock shelter row for optimistic concurrency check.
	SELECT stash_version
		INTO v_current_version
		FROM efa_shelters
		WHERE mercenary_id = p_mercenary_id
		FOR UPDATE;

	IF v_current_version IS NULL THEN
		ROLLBACK;
		SELECT 'shelter_not_found' AS result_code, 0 AS stash_version, 0 AS replayed;
		LEAVE proc_body;
	END IF;

	IF v_current_version <> p_expected_version THEN
		ROLLBACK;
		SELECT 'version_mismatch' AS result_code, v_current_version AS stash_version, 0 AS replayed;
		LEAVE proc_body;
	END IF;

	-- Verify item belongs to this mercenary.
	SELECT COUNT(*)
		INTO v_item_exists
		FROM efa_item_instances
		WHERE id = p_item_id AND mercenary_id = p_mercenary_id
		FOR UPDATE;

	IF v_item_exists = 0 THEN
		ROLLBACK;
		SELECT 'item_not_found' AS result_code, v_current_version AS stash_version, 0 AS replayed;
		LEAVE proc_body;
	END IF;

	IF p_location_kind = 'container' THEN
		IF p_parent_item_id IS NULL OR p_parent_item_id = p_item_id THEN
			ROLLBACK;
			SELECT 'invalid_parent' AS result_code, v_current_version AS stash_version, 0 AS replayed;
			LEAVE proc_body;
		END IF;

		SELECT COUNT(*)
			INTO v_parent_exists
			FROM efa_item_instances
			WHERE id = p_parent_item_id AND mercenary_id = p_mercenary_id
			FOR UPDATE;

		IF v_parent_exists = 0 THEN
			ROLLBACK;
			SELECT 'parent_not_found' AS result_code, v_current_version AS stash_version, 0 AS replayed;
			LEAVE proc_body;
		END IF;

		-- Guard against placing a container inside itself via any nesting chain.
		WITH RECURSIVE ancestors AS (
			SELECT id, parent_item_id
			FROM efa_item_instances
			WHERE id = p_parent_item_id AND mercenary_id = p_mercenary_id
			UNION ALL
			SELECT i.id, i.parent_item_id
			FROM efa_item_instances i
			INNER JOIN ancestors a ON i.id = a.parent_item_id
			WHERE i.mercenary_id = p_mercenary_id
		)
		SELECT COUNT(*)
			INTO v_cycle_found
			FROM ancestors
			WHERE id = p_item_id;

		IF v_cycle_found > 0 THEN
			ROLLBACK;
			SELECT 'cycle_detected' AS result_code, v_current_version AS stash_version, 0 AS replayed;
			LEAVE proc_body;
		END IF;
	ELSEIF p_location_kind = 'equipped' THEN
		SELECT COUNT(*)
			INTO v_slot_occupied
			FROM efa_item_instances
			WHERE mercenary_id = p_mercenary_id
				AND location_kind = 'equipped'
				AND equip_slot = p_equip_slot
				AND id <> p_item_id
			FOR UPDATE;

		IF v_slot_occupied > 0 THEN
			ROLLBACK;
			SELECT 'slot_occupied' AS result_code, v_current_version AS stash_version, 0 AS replayed;
			LEAVE proc_body;
		END IF;
	END IF;

	UPDATE efa_item_instances
		SET
			location_kind = p_location_kind,
			parent_item_id = CASE WHEN p_location_kind = 'container' THEN p_parent_item_id ELSE NULL END,
			equip_slot = CASE WHEN p_location_kind = 'equipped' THEN p_equip_slot ELSE NULL END,
			grid_x = CASE WHEN p_location_kind IN ('stash', 'container') THEN p_grid_x ELSE NULL END,
			grid_y = CASE WHEN p_location_kind IN ('stash', 'container') THEN p_grid_y ELSE NULL END,
			rotated = CASE WHEN p_location_kind IN ('stash', 'container') THEN IF(p_rotated <> 0, 1, 0) ELSE 0 END
		WHERE id = p_item_id AND mercenary_id = p_mercenary_id;

	IF p_simulate_fail <> 0 THEN
		SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'EFA_SIMULATED_MID_TX_FAILURE';
	END IF;

	SET v_new_version = v_current_version + 1;

	UPDATE efa_shelters
		SET stash_version = v_new_version
		WHERE mercenary_id = p_mercenary_id;

	IF p_op_key IS NOT NULL AND p_op_key <> '' THEN
		INSERT INTO efa_idempotency_ops (op_key, mercenary_id, op_type, status, result_version)
		VALUES (p_op_key, p_mercenary_id, 'move_item', 'ok', v_new_version);
	END IF;

	COMMIT;

	SELECT 'ok' AS result_code, v_new_version AS stash_version, 0 AS replayed;
END$$

DELIMITER ;
