-- EFA Migration 002: Stage C temporary raids, 2x2 secure container, raid outcomes, quest stash, and crash rollback.
-- Target engine: MySQL 8.4+ (InnoDB, utf8mb4_unicode_ci).

ALTER TABLE efa_mercenaries
	ADD COLUMN active_participation_id BIGINT UNSIGNED NULL AFTER is_active,
	ADD COLUMN pending_crash_notice TINYINT(1) NOT NULL DEFAULT 0 AFTER active_participation_id;

ALTER TABLE efa_item_instances
	ADD COLUMN in_raid_participation_id BIGINT UNSIGNED NULL AFTER flea_eligible,
	ADD KEY idx_efa_items_raid_part (in_raid_participation_id);

CREATE TABLE IF NOT EXISTS efa_raids (
	id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
	map_id VARCHAR(64) NOT NULL,
	status ENUM('preparing', 'active', 'closed', 'aborted_crash') NOT NULL DEFAULT 'active',
	duration_seconds INT UNSIGNED NOT NULL DEFAULT 3600,
	started_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
	ends_at TIMESTAMP NOT NULL,
	closed_at TIMESTAMP NULL,
	KEY idx_efa_raids_status (status)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS efa_raid_participations (
	id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
	raid_id BIGINT UNSIGNED NOT NULL,
	mercenary_id BIGINT UNSIGNED NOT NULL,
	status ENUM('active', 'extracted', 'died', 'timeout', 'aborted_crash') NOT NULL DEFAULT 'active',
	start_op_key VARCHAR(64) NOT NULL,
	finish_op_key VARCHAR(64) NULL,
	entry_snapshot_json LONGTEXT NOT NULL,
	report_json JSON NULL,
	started_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
	ended_at TIMESTAMP NULL,
	UNIQUE KEY uq_efa_part_start_op (start_op_key),
	UNIQUE KEY uq_efa_part_finish_op (finish_op_key),
	UNIQUE KEY uq_efa_part_raid_merc (raid_id, mercenary_id),
	KEY idx_efa_part_merc_status (mercenary_id, status),
	CONSTRAINT fk_efa_part_raid
		FOREIGN KEY (raid_id) REFERENCES efa_raids(id)
		ON DELETE RESTRICT ON UPDATE RESTRICT,
	CONSTRAINT fk_efa_part_merc
		FOREIGN KEY (mercenary_id) REFERENCES efa_mercenaries(id)
		ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS efa_quest_stash_items (
	id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
	mercenary_id BIGINT UNSIGNED NOT NULL,
	quest_item_type_id VARCHAR(64) NOT NULL,
	source_raid_id BIGINT UNSIGNED NULL,
	acquired_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
	KEY idx_efa_quest_stash_merc (mercenary_id),
	CONSTRAINT fk_efa_quest_stash_merc
		FOREIGN KEY (mercenary_id) REFERENCES efa_mercenaries(id)
		ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

DROP PROCEDURE IF EXISTS efa_sp_ensure_profile;
DROP PROCEDURE IF EXISTS efa_sp_move_item;
DROP PROCEDURE IF EXISTS efa_sp_start_raid;
DROP PROCEDURE IF EXISTS efa_sp_cancel_raid_prepare;
DROP PROCEDURE IF EXISTS efa_sp_finish_participation;
DROP PROCEDURE IF EXISTS efa_sp_close_raid;
DROP PROCEDURE IF EXISTS efa_sp_recover_crashed_raids;
DROP PROCEDURE IF EXISTS efa_sp_ack_crash_notice;

DELIMITER $$

CREATE PROCEDURE efa_sp_ensure_profile(
	IN p_ckey VARCHAR(64),
	IN p_display_name VARCHAR(64)
)
BEGIN
	DECLARE v_account_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_merc_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_starter_granted TINYINT(1) DEFAULT 0;
	DECLARE v_active_part_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_crash_notice TINYINT(1) DEFAULT 0;
	DECLARE v_stash_width SMALLINT UNSIGNED DEFAULT 12;
	DECLARE v_stash_height SMALLINT UNSIGNED DEFAULT 50;
	DECLARE v_stash_version BIGINT UNSIGNED DEFAULT 1;
	DECLARE v_display_name VARCHAR(64) DEFAULT p_display_name;
	DECLARE v_created_now TINYINT(1) DEFAULT 0;
	DECLARE v_backpack_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_rig_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_has_secure INT DEFAULT 0;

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

	SELECT display_name, starter_kit_granted, active_participation_id, pending_crash_notice
		INTO v_display_name, v_starter_granted, v_active_part_id, v_crash_notice
		FROM efa_mercenaries
		WHERE id = v_merc_id
		FOR UPDATE;

	IF v_starter_granted = 0 THEN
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

		INSERT INTO efa_item_instances (
			mercenary_id, type_id, location_kind, grid_x, grid_y, rotated, quantity, flea_eligible
		) VALUES (
			v_merc_id, 'backpack_test_4x4', 'stash', 3, 0, 0, 1, 0
		);

		UPDATE efa_mercenaries
			SET starter_kit_granted = 1
			WHERE id = v_merc_id;
	END IF;

	-- Ensure every mercenary (including upgraded Stage B profiles) has a 2x2 secure container in the 'secure' slot.
	SELECT COUNT(*)
		INTO v_has_secure
		FROM efa_item_instances
		WHERE mercenary_id = v_merc_id
			AND location_kind = 'equipped'
			AND equip_slot = 'secure';

	IF v_has_secure = 0 THEN
		INSERT INTO efa_item_instances (
			mercenary_id, type_id, location_kind, equip_slot, quantity, flea_eligible
		) VALUES (
			v_merc_id, 'secure_container_2x2', 'equipped', 'secure', 1, 0
		);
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
		v_created_now AS created_now,
		v_active_part_id AS active_participation_id,
		v_crash_notice AS pending_crash_notice;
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
	DECLARE v_item_raid_part BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_item_slot VARCHAR(32) DEFAULT NULL;
	DECLARE v_item_exists INT DEFAULT 0;
	DECLARE v_parent_exists INT DEFAULT 0;
	DECLARE v_parent_raid_part BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_cycle_found INT DEFAULT 0;
	DECLARE v_slot_occupied INT DEFAULT 0;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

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

	SELECT COUNT(*), MAX(in_raid_participation_id), MAX(equip_slot)
		INTO v_item_exists, v_item_raid_part, v_item_slot
		FROM efa_item_instances
		WHERE id = p_item_id AND mercenary_id = p_mercenary_id
		FOR UPDATE;

	IF v_item_exists = 0 THEN
		ROLLBACK;
		SELECT 'item_not_found' AS result_code, v_current_version AS stash_version, 0 AS replayed;
		LEAVE proc_body;
	END IF;

	IF v_item_raid_part IS NOT NULL THEN
		ROLLBACK;
		SELECT 'item_in_raid' AS result_code, v_current_version AS stash_version, 0 AS replayed;
		LEAVE proc_body;
	END IF;

	IF v_item_slot = 'secure' AND (p_location_kind <> 'equipped' OR p_equip_slot <> 'secure') THEN
		ROLLBACK;
		SELECT 'secure_locked' AS result_code, v_current_version AS stash_version, 0 AS replayed;
		LEAVE proc_body;
	END IF;

	IF p_location_kind = 'container' THEN
		IF p_parent_item_id IS NULL OR p_parent_item_id = p_item_id THEN
			ROLLBACK;
			SELECT 'invalid_parent' AS result_code, v_current_version AS stash_version, 0 AS replayed;
			LEAVE proc_body;
		END IF;

		SELECT COUNT(*), MAX(in_raid_participation_id)
			INTO v_parent_exists, v_parent_raid_part
			FROM efa_item_instances
			WHERE id = p_parent_item_id AND mercenary_id = p_mercenary_id
			FOR UPDATE;

		IF v_parent_exists = 0 THEN
			ROLLBACK;
			SELECT 'parent_not_found' AS result_code, v_current_version AS stash_version, 0 AS replayed;
			LEAVE proc_body;
		END IF;

		IF v_parent_raid_part IS NOT NULL THEN
			ROLLBACK;
			SELECT 'parent_in_raid' AS result_code, v_current_version AS stash_version, 0 AS replayed;
			LEAVE proc_body;
		END IF;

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

CREATE PROCEDURE efa_sp_start_raid(
	IN p_op_key VARCHAR(64),
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_map_id VARCHAR(64),
	IN p_duration_seconds INT UNSIGNED
)
proc_body: BEGIN
	DECLARE v_existing_part_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_existing_raid_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_active_part_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_raid_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_part_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_snapshot LONGTEXT DEFAULT '[]';
	DECLARE v_new_version BIGINT UNSIGNED DEFAULT 1;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	-- Idempotent replay for duplicate button clicks.
	SELECT id, raid_id
		INTO v_existing_part_id, v_existing_raid_id
		FROM efa_raid_participations
		WHERE start_op_key = p_op_key AND mercenary_id = p_mercenary_id
		FOR UPDATE;

	IF v_existing_part_id IS NOT NULL THEN
		SELECT stash_version INTO v_new_version FROM efa_shelters WHERE mercenary_id = p_mercenary_id;
		COMMIT;
		SELECT 'ok' AS result_code, v_existing_raid_id AS raid_id, v_existing_part_id AS participation_id, v_new_version AS stash_version, 1 AS replayed;
		LEAVE proc_body;
	END IF;

	SELECT active_participation_id
		INTO v_active_part_id
		FROM efa_mercenaries
		WHERE id = p_mercenary_id
		FOR UPDATE;

	IF v_active_part_id IS NOT NULL THEN
		ROLLBACK;
		SELECT 'already_in_raid' AS result_code, 0 AS raid_id, v_active_part_id AS participation_id, 0 AS stash_version, 0 AS replayed;
		LEAVE proc_body;
	END IF;

	SELECT stash_version
		INTO v_new_version
		FROM efa_shelters
		WHERE mercenary_id = p_mercenary_id
		FOR UPDATE;

	-- Capture exact snapshot of all equipped gear and nested contents before entering raid.
	WITH RECURSIVE carried AS (
		SELECT id, type_id, location_kind, parent_item_id, equip_slot, grid_x, grid_y, rotated, quantity, durability, max_durability, flea_eligible
		FROM efa_item_instances
		WHERE mercenary_id = p_mercenary_id AND location_kind = 'equipped'
		UNION ALL
		SELECT i.id, i.type_id, i.location_kind, i.parent_item_id, i.equip_slot, i.grid_x, i.grid_y, i.rotated, i.quantity, i.durability, i.max_durability, i.flea_eligible
		FROM efa_item_instances i
		INNER JOIN carried c ON i.parent_item_id = c.id
		WHERE i.mercenary_id = p_mercenary_id
	)
	SELECT COALESCE(
		JSON_ARRAYAGG(
			JSON_OBJECT(
				'id', id,
				'type_id', type_id,
				'location_kind', location_kind,
				'parent_item_id', parent_item_id,
				'equip_slot', equip_slot,
				'grid_x', grid_x,
				'grid_y', grid_y,
				'rotated', rotated,
				'quantity', quantity,
				'durability', CAST(durability AS DOUBLE),
				'max_durability', CAST(max_durability AS DOUBLE),
				'flea_eligible', flea_eligible
			)
		),
		'[]'
	)
	INTO v_snapshot
	FROM carried;

	INSERT INTO efa_raids (map_id, status, duration_seconds, ends_at)
	VALUES (p_map_id, 'active', p_duration_seconds, DATE_ADD(CURRENT_TIMESTAMP, INTERVAL p_duration_seconds SECOND));
	SET v_raid_id = LAST_INSERT_ID();

	INSERT INTO efa_raid_participations (raid_id, mercenary_id, status, start_op_key, entry_snapshot_json)
	VALUES (v_raid_id, p_mercenary_id, 'active', p_op_key, v_snapshot);
	SET v_part_id = LAST_INSERT_ID();

	-- Lock all carried items so they cannot be touched from the shelter while in raid.
	UPDATE efa_item_instances
		SET in_raid_participation_id = v_part_id
		WHERE mercenary_id = p_mercenary_id
			AND id IN (
				SELECT id FROM (
					WITH RECURSIVE carried_ids AS (
						SELECT id FROM efa_item_instances
						WHERE mercenary_id = p_mercenary_id AND location_kind = 'equipped'
						UNION ALL
						SELECT i.id FROM efa_item_instances i
						INNER JOIN carried_ids c ON i.parent_item_id = c.id
						WHERE i.mercenary_id = p_mercenary_id
					)
					SELECT id FROM carried_ids
				) AS t
			);

	SET v_new_version = v_new_version + 1;

	UPDATE efa_shelters
		SET stash_version = v_new_version
		WHERE mercenary_id = p_mercenary_id;

	UPDATE efa_mercenaries
		SET active_participation_id = v_part_id
		WHERE id = p_mercenary_id;

	COMMIT;

	SELECT 'ok' AS result_code, v_raid_id AS raid_id, v_part_id AS participation_id, v_new_version AS stash_version, 0 AS replayed;
END$$

CREATE PROCEDURE efa_sp_cancel_raid_prepare(
	IN p_participation_id BIGINT UNSIGNED,
	IN p_mercenary_id BIGINT UNSIGNED
)
BEGIN
	DECLARE v_raid_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_status VARCHAR(32) DEFAULT NULL;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	SELECT raid_id, status
		INTO v_raid_id, v_status
		FROM efa_raid_participations
		WHERE id = p_participation_id AND mercenary_id = p_mercenary_id
		FOR UPDATE;

	IF v_status = 'active' THEN
		UPDATE efa_item_instances
			SET in_raid_participation_id = NULL
			WHERE mercenary_id = p_mercenary_id AND in_raid_participation_id = p_participation_id;

		UPDATE efa_raid_participations
			SET status = 'aborted_crash', ended_at = CURRENT_TIMESTAMP
			WHERE id = p_participation_id;

		UPDATE efa_raids
			SET status = 'aborted_crash', closed_at = CURRENT_TIMESTAMP
			WHERE id = v_raid_id AND status IN ('preparing', 'active');

		UPDATE efa_mercenaries
			SET active_participation_id = NULL
			WHERE id = p_mercenary_id AND active_participation_id = p_participation_id;

		UPDATE efa_shelters
			SET stash_version = stash_version + 1
			WHERE mercenary_id = p_mercenary_id;
	END IF;

	COMMIT;
	SELECT 'ok' AS result_code;
END$$

CREATE PROCEDURE efa_sp_finish_participation(
	IN p_op_key VARCHAR(64),
	IN p_participation_id BIGINT UNSIGNED,
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_outcome VARCHAR(16),
	IN p_new_items_json LONGTEXT,
	IN p_quest_items_json LONGTEXT,
	IN p_report_json JSON
)
proc_body: BEGIN
	DECLARE v_raid_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_current_status VARCHAR(32) DEFAULT NULL;
	DECLARE v_new_version BIGINT UNSIGNED DEFAULT 1;
	DECLARE v_secure_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_deleted_rows INT DEFAULT 1;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	SELECT raid_id, status
		INTO v_raid_id, v_current_status
		FROM efa_raid_participations
		WHERE id = p_participation_id AND mercenary_id = p_mercenary_id
		FOR UPDATE;

	IF v_current_status IS NULL THEN
		ROLLBACK;
		SELECT 'participation_not_found' AS result_code, '' AS committed_outcome, 0 AS stash_version, 0 AS replayed;
		LEAVE proc_body;
	END IF;

	SELECT stash_version
		INTO v_new_version
		FROM efa_shelters
		WHERE mercenary_id = p_mercenary_id
		FOR UPDATE;

	-- Terminal outcome guarantee: once finished, repeated calls never mutate state or change outcome.
	IF v_current_status <> 'active' THEN
		COMMIT;
		SELECT 'ok' AS result_code, v_current_status AS committed_outcome, v_new_version AS stash_version, 1 AS replayed;
		LEAVE proc_body;
	END IF;

	IF p_outcome = 'extracted' THEN
		-- Unlock all carried gear so it returns safely home.
		UPDATE efa_item_instances
			SET in_raid_participation_id = NULL
			WHERE mercenary_id = p_mercenary_id AND in_raid_participation_id = p_participation_id;

		-- Insert newly found raid loot with flea_eligible = 1.
		IF p_new_items_json IS NOT NULL AND p_new_items_json <> '' AND p_new_items_json <> '[]' THEN
			INSERT INTO efa_item_instances (
				mercenary_id, type_id, location_kind, parent_item_id, grid_x, grid_y, rotated, quantity, durability, max_durability, flea_eligible
			)
			SELECT
				p_mercenary_id,
				jt.type_id,
				jt.location_kind,
				jt.parent_item_id,
				jt.grid_x,
				jt.grid_y,
				IF(COALESCE(jt.rotated, 0) <> 0, 1, 0),
				COALESCE(jt.quantity, 1),
				jt.durability,
				jt.max_durability,
				1
			FROM JSON_TABLE(
				p_new_items_json,
				'$[*]' COLUMNS (
					type_id VARCHAR(64) PATH '$.type_id',
					location_kind VARCHAR(16) PATH '$.location_kind',
					parent_item_id BIGINT UNSIGNED PATH '$.parent_item_id',
					grid_x SMALLINT UNSIGNED PATH '$.grid_x',
					grid_y SMALLINT UNSIGNED PATH '$.grid_y',
					rotated TINYINT PATH '$.rotated',
					quantity INT UNSIGNED PATH '$.quantity',
					durability DECIMAL(10,2) PATH '$.durability',
					max_durability DECIMAL(10,2) PATH '$.max_durability'
				)
			) AS jt;
		END IF;

		-- Persist extracted raid quest items to the mercenary's home quest stash.
		IF p_quest_items_json IS NOT NULL AND p_quest_items_json <> '' AND p_quest_items_json <> '[]' THEN
			INSERT INTO efa_quest_stash_items (mercenary_id, quest_item_type_id, source_raid_id)
			SELECT p_mercenary_id, jt.quest_item_type_id, v_raid_id
			FROM JSON_TABLE(
				p_quest_items_json,
				'$[*]' COLUMNS (
					quest_item_type_id VARCHAR(64) PATH '$'
				)
			) AS jt;
		END IF;
	ELSE
		-- Death or timeout: secure container + its contents survive; other carried gear & raid quest items are lost.
		SELECT id
			INTO v_secure_id
			FROM efa_item_instances
			WHERE mercenary_id = p_mercenary_id
				AND location_kind = 'equipped'
				AND equip_slot = 'secure'
			LIMIT 1
			FOR UPDATE;

		IF v_secure_id IS NOT NULL THEN
			UPDATE efa_item_instances
				SET in_raid_participation_id = NULL
				WHERE mercenary_id = p_mercenary_id
					AND (id = v_secure_id OR parent_item_id = v_secure_id);
		END IF;

		-- Delete lost carried items leaf-first so self-referencing FK fk_efa_items_parent stays satisfied.
		WHILE v_deleted_rows > 0 DO
			DELETE FROM efa_item_instances
			WHERE mercenary_id = p_mercenary_id
				AND in_raid_participation_id = p_participation_id
				AND id NOT IN (
					SELECT pid FROM (
						SELECT DISTINCT parent_item_id AS pid
						FROM efa_item_instances
						WHERE mercenary_id = p_mercenary_id
							AND parent_item_id IS NOT NULL
					) AS parents
				);
			SET v_deleted_rows = ROW_COUNT();
		END WHILE;

		-- Insert newly found items saved inside the 2x2 secure container with flea_eligible = 0.
		IF v_secure_id IS NOT NULL AND p_new_items_json IS NOT NULL AND p_new_items_json <> '' AND p_new_items_json <> '[]' THEN
			INSERT INTO efa_item_instances (
				mercenary_id, type_id, location_kind, parent_item_id, grid_x, grid_y, rotated, quantity, durability, max_durability, flea_eligible
			)
			SELECT
				p_mercenary_id,
				jt.type_id,
				'container',
				v_secure_id,
				jt.grid_x,
				jt.grid_y,
				IF(COALESCE(jt.rotated, 0) <> 0, 1, 0),
				COALESCE(jt.quantity, 1),
				jt.durability,
				jt.max_durability,
				0
			FROM JSON_TABLE(
				p_new_items_json,
				'$[*]' COLUMNS (
					type_id VARCHAR(64) PATH '$.type_id',
					parent_item_id BIGINT UNSIGNED PATH '$.parent_item_id',
					grid_x SMALLINT UNSIGNED PATH '$.grid_x',
					grid_y SMALLINT UNSIGNED PATH '$.grid_y',
					rotated TINYINT PATH '$.rotated',
					quantity INT UNSIGNED PATH '$.quantity',
					durability DECIMAL(10,2) PATH '$.durability',
					max_durability DECIMAL(10,2) PATH '$.max_durability'
				)
			) AS jt
			WHERE jt.parent_item_id = v_secure_id;
		END IF;
	END IF;

	SET v_new_version = v_new_version + 1;

	UPDATE efa_raid_participations
		SET
			status = p_outcome,
			finish_op_key = p_op_key,
			report_json = p_report_json,
			ended_at = CURRENT_TIMESTAMP
		WHERE id = p_participation_id;

	UPDATE efa_mercenaries
		SET active_participation_id = NULL
		WHERE id = p_mercenary_id AND active_participation_id = p_participation_id;

	UPDATE efa_shelters
		SET stash_version = v_new_version
		WHERE mercenary_id = p_mercenary_id;

	COMMIT;

	SELECT 'ok' AS result_code, p_outcome AS committed_outcome, v_new_version AS stash_version, 0 AS replayed;
END$$

CREATE PROCEDURE efa_sp_close_raid(
	IN p_raid_id BIGINT UNSIGNED
)
BEGIN
	UPDATE efa_raids
		SET status = 'closed', closed_at = CURRENT_TIMESTAMP
		WHERE id = p_raid_id AND status = 'active';
	SELECT ROW_COUNT() AS closed_count;
END$$

CREATE PROCEDURE efa_sp_recover_crashed_raids()
BEGIN
	DECLARE v_done INT DEFAULT 0;
	DECLARE v_part_id BIGINT UNSIGNED;
	DECLARE v_merc_id BIGINT UNSIGNED;
	DECLARE v_snapshot LONGTEXT;
	DECLARE v_recovered INT DEFAULT 0;
	DECLARE v_deleted_rows INT DEFAULT 1;
	DECLARE v_inserted_rows INT DEFAULT 1;
	DECLARE v_depth_guard INT DEFAULT 0;

	DECLARE cur_active CURSOR FOR
		SELECT id, mercenary_id, entry_snapshot_json
		FROM efa_raid_participations
		WHERE status = 'active'
		FOR UPDATE;

	DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	OPEN cur_active;
	read_loop: LOOP
		FETCH cur_active INTO v_part_id, v_merc_id, v_snapshot;
		IF v_done = 1 THEN
			LEAVE read_loop;
		END IF;

		-- Remove any items still locked to this unfinished participation (leaf-first) so exact snapshot can be restored cleanly.
		SET v_deleted_rows = 1;
		WHILE v_deleted_rows > 0 DO
			DELETE FROM efa_item_instances
			WHERE mercenary_id = v_merc_id
				AND in_raid_participation_id = v_part_id
				AND id NOT IN (
					SELECT pid FROM (
						SELECT DISTINCT parent_item_id AS pid
						FROM efa_item_instances
						WHERE mercenary_id = v_merc_id
							AND parent_item_id IS NOT NULL
					) AS parents
				);
			SET v_deleted_rows = ROW_COUNT();
		END WHILE;

		-- Restore pre-raid snapshot: parents (equipped) first, then nested children.
		-- INSERT IGNORE skips any item ID that was already transferred to another mercenary who finished extraction.
		IF v_snapshot IS NOT NULL AND v_snapshot <> '' AND v_snapshot <> '[]' THEN
			INSERT IGNORE INTO efa_item_instances (
				id, mercenary_id, type_id, location_kind, parent_item_id, equip_slot, grid_x, grid_y, rotated, quantity, durability, max_durability, flea_eligible, in_raid_participation_id
			)
			SELECT
				jt.id, v_merc_id, jt.type_id, jt.location_kind, NULL, jt.equip_slot, jt.grid_x, jt.grid_y,
				IF(COALESCE(jt.rotated, 0) <> 0, 1, 0), COALESCE(jt.quantity, 1), jt.durability, jt.max_durability,
				IF(COALESCE(jt.flea_eligible, 0) <> 0, 1, 0), NULL
			FROM JSON_TABLE(
				v_snapshot,
				'$[*]' COLUMNS (
					id BIGINT UNSIGNED PATH '$.id',
					type_id VARCHAR(64) PATH '$.type_id',
					location_kind VARCHAR(16) PATH '$.location_kind',
					parent_item_id BIGINT UNSIGNED PATH '$.parent_item_id',
					equip_slot VARCHAR(32) PATH '$.equip_slot',
					grid_x SMALLINT UNSIGNED PATH '$.grid_x',
					grid_y SMALLINT UNSIGNED PATH '$.grid_y',
					rotated TINYINT PATH '$.rotated',
					quantity INT UNSIGNED PATH '$.quantity',
					durability DECIMAL(10,2) PATH '$.durability',
					max_durability DECIMAL(10,2) PATH '$.max_durability',
					flea_eligible TINYINT PATH '$.flea_eligible'
				)
			) AS jt
			WHERE jt.parent_item_id IS NULL;

			SET v_inserted_rows = 1;
			SET v_depth_guard = 0;
			WHILE v_inserted_rows > 0 AND v_depth_guard < 16 DO
				INSERT IGNORE INTO efa_item_instances (
					id, mercenary_id, type_id, location_kind, parent_item_id, equip_slot, grid_x, grid_y, rotated, quantity, durability, max_durability, flea_eligible, in_raid_participation_id
				)
				SELECT
					jt.id, v_merc_id, jt.type_id, jt.location_kind, jt.parent_item_id, jt.equip_slot, jt.grid_x, jt.grid_y,
					IF(COALESCE(jt.rotated, 0) <> 0, 1, 0), COALESCE(jt.quantity, 1), jt.durability, jt.max_durability,
					IF(COALESCE(jt.flea_eligible, 0) <> 0, 1, 0), NULL
				FROM JSON_TABLE(
					v_snapshot,
					'$[*]' COLUMNS (
						id BIGINT UNSIGNED PATH '$.id',
						type_id VARCHAR(64) PATH '$.type_id',
						location_kind VARCHAR(16) PATH '$.location_kind',
						parent_item_id BIGINT UNSIGNED PATH '$.parent_item_id',
						equip_slot VARCHAR(32) PATH '$.equip_slot',
						grid_x SMALLINT UNSIGNED PATH '$.grid_x',
						grid_y SMALLINT UNSIGNED PATH '$.grid_y',
						rotated TINYINT PATH '$.rotated',
						quantity INT UNSIGNED PATH '$.quantity',
						durability DECIMAL(10,2) PATH '$.durability',
						max_durability DECIMAL(10,2) PATH '$.max_durability',
						flea_eligible TINYINT PATH '$.flea_eligible'
					)
				) AS jt
				WHERE jt.parent_item_id IS NOT NULL
					AND EXISTS (SELECT 1 FROM efa_item_instances p WHERE p.id = jt.parent_item_id AND p.mercenary_id = v_merc_id);
				SET v_inserted_rows = ROW_COUNT();
				SET v_depth_guard = v_depth_guard + 1;
			END WHILE;
		END IF;

		UPDATE efa_raid_participations
			SET status = 'aborted_crash', ended_at = CURRENT_TIMESTAMP
			WHERE id = v_part_id;

		UPDATE efa_mercenaries
			SET active_participation_id = NULL, pending_crash_notice = 1
			WHERE id = v_merc_id;

		UPDATE efa_shelters
			SET stash_version = stash_version + 1
			WHERE mercenary_id = v_merc_id;

		SET v_recovered = v_recovered + 1;
	END LOOP;
	CLOSE cur_active;

	UPDATE efa_raids
		SET status = 'aborted_crash', closed_at = CURRENT_TIMESTAMP
		WHERE status IN ('preparing', 'active');

	COMMIT;

	SELECT v_recovered AS recovered_participations;
END$$

CREATE PROCEDURE efa_sp_ack_crash_notice(
	IN p_mercenary_id BIGINT UNSIGNED
)
BEGIN
	UPDATE efa_mercenaries
		SET pending_crash_notice = 0
		WHERE id = p_mercenary_id;
	SELECT 'ok' AS result_code;
END$$

DELIMITER ;
