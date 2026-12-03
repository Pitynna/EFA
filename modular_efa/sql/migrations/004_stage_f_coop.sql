-- EFA Migration 004: Stage F cooperative raids, cross-player item ownership preservation,
-- and 7-day direct/offline personal messaging.
-- Target engine: MySQL 8.4+ (InnoDB, utf8mb4_unicode_ci).

CREATE TABLE IF NOT EXISTS efa_raid_dropped_items (
	item_id BIGINT UNSIGNED NOT NULL PRIMARY KEY,
	raid_id BIGINT UNSIGNED NOT NULL,
	original_mercenary_id BIGINT UNSIGNED NOT NULL,
	original_participation_id BIGINT UNSIGNED NOT NULL,
	type_id VARCHAR(64) NOT NULL,
	quantity INT UNSIGNED NOT NULL DEFAULT 1,
	durability DECIMAL(10,2) NULL,
	max_durability DECIMAL(10,2) NULL,
	claimed_by_mercenary_id BIGINT UNSIGNED NULL,
	held_by_living_bot TINYINT(1) NOT NULL DEFAULT 0,
	created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
	KEY idx_efa_dropped_raid (raid_id, claimed_by_mercenary_id),
	CONSTRAINT fk_efa_dropped_raid
		FOREIGN KEY (raid_id) REFERENCES efa_raids(id)
		ON DELETE RESTRICT ON UPDATE RESTRICT,
	CONSTRAINT fk_efa_dropped_orig_merc
		FOREIGN KEY (original_mercenary_id) REFERENCES efa_mercenaries(id)
		ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS efa_direct_messages (
	id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
	sender_ckey VARCHAR(64) NOT NULL,
	sender_name VARCHAR(64) NOT NULL,
	recipient_ckey VARCHAR(64) NOT NULL,
	body VARCHAR(512) NOT NULL,
	is_read TINYINT(1) NOT NULL DEFAULT 0,
	created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
	expires_at TIMESTAMP NOT NULL,
	KEY idx_efa_dm_recipient (recipient_ckey, expires_at),
	KEY idx_efa_dm_sender (sender_ckey, expires_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

DROP PROCEDURE IF EXISTS efa_sp_start_group_raid;
DROP PROCEDURE IF EXISTS efa_sp_finish_participation;
DROP PROCEDURE IF EXISTS efa_sp_transfer_raid_item_on_extract;
DROP PROCEDURE IF EXISTS efa_sp_send_direct_message;
DROP PROCEDURE IF EXISTS efa_sp_fetch_direct_messages;
DROP PROCEDURE IF EXISTS efa_sp_purge_expired_messages;

DELIMITER $$

-- Atomically starts ONE shared raid copy for 1..5 squad members.
-- p_members_json format: [{"mercenary_id": 1, "op_key": "..."}, ...]
CREATE PROCEDURE efa_sp_start_group_raid(
	IN p_map_id VARCHAR(64),
	IN p_duration_seconds INT UNSIGNED,
	IN p_members_json LONGTEXT
)
proc_body: BEGIN
	DECLARE v_member_count INT DEFAULT 0;
	DECLARE v_busy_count INT DEFAULT 0;
	DECLARE v_raid_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_done INT DEFAULT 0;
	DECLARE v_merc_id BIGINT UNSIGNED;
	DECLARE v_op_key VARCHAR(64);
	DECLARE v_part_id BIGINT UNSIGNED;
	DECLARE v_snapshot LONGTEXT;
	DECLARE v_new_version BIGINT UNSIGNED;
	DECLARE v_results_json LONGTEXT DEFAULT '[]';

	DECLARE cur_members CURSOR FOR
		SELECT mercenary_id, op_key
		FROM tmp_efa_group_members
		ORDER BY mercenary_id ASC;

	DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		DROP TEMPORARY TABLE IF EXISTS tmp_efa_group_members;
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	DROP TEMPORARY TABLE IF EXISTS tmp_efa_group_members;
	CREATE TEMPORARY TABLE tmp_efa_group_members (
		mercenary_id BIGINT UNSIGNED NOT NULL PRIMARY KEY,
		op_key VARCHAR(64) NOT NULL
	) ENGINE=Memory;

	INSERT INTO tmp_efa_group_members (mercenary_id, op_key)
	SELECT DISTINCT jt.mercenary_id, jt.op_key
	FROM JSON_TABLE(
		p_members_json,
		'$[*]' COLUMNS (
			mercenary_id BIGINT UNSIGNED PATH '$.mercenary_id',
			op_key VARCHAR(64) PATH '$.op_key'
		)
	) AS jt;

	SELECT COUNT(*) INTO v_member_count FROM tmp_efa_group_members;
	IF v_member_count < 1 OR v_member_count > 5 THEN
		DROP TEMPORARY TABLE IF EXISTS tmp_efa_group_members;
		ROLLBACK;
		SELECT 'invalid_squad_size' AS result_code, 0 AS raid_id, '[]' AS participations_json;
		LEAVE proc_body;
	END IF;

	-- Lock all mercenaries in deterministic ascending ID order to avoid deadlocks.
	SELECT COUNT(*)
		INTO v_busy_count
		FROM efa_mercenaries m
		INNER JOIN tmp_efa_group_members g ON g.mercenary_id = m.id
		WHERE m.active_participation_id IS NOT NULL
		FOR UPDATE;

	IF v_busy_count > 0 THEN
		DROP TEMPORARY TABLE IF EXISTS tmp_efa_group_members;
		ROLLBACK;
		SELECT 'member_already_in_raid' AS result_code, 0 AS raid_id, '[]' AS participations_json;
		LEAVE proc_body;
	END IF;

	INSERT INTO efa_raids (map_id, status, duration_seconds, ends_at)
	VALUES (p_map_id, 'active', p_duration_seconds, DATE_ADD(CURRENT_TIMESTAMP, INTERVAL p_duration_seconds SECOND));
	SET v_raid_id = LAST_INSERT_ID();

	OPEN cur_members;
	member_loop: LOOP
		FETCH cur_members INTO v_merc_id, v_op_key;
		IF v_done = 1 THEN
			LEAVE member_loop;
		END IF;

		SELECT stash_version
			INTO v_new_version
			FROM efa_shelters
			WHERE mercenary_id = v_merc_id
			FOR UPDATE;

		WITH RECURSIVE carried AS (
			SELECT id, type_id, location_kind, parent_item_id, equip_slot, grid_x, grid_y, rotated, quantity, durability, max_durability, flea_eligible
			FROM efa_item_instances
			WHERE mercenary_id = v_merc_id AND location_kind = 'equipped'
			UNION ALL
			SELECT i.id, i.type_id, i.location_kind, i.parent_item_id, i.equip_slot, i.grid_x, i.grid_y, i.rotated, i.quantity, i.durability, i.max_durability, i.flea_eligible
			FROM efa_item_instances i
			INNER JOIN carried c ON i.parent_item_id = c.id
			WHERE i.mercenary_id = v_merc_id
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

		INSERT INTO efa_raid_participations (raid_id, mercenary_id, status, start_op_key, entry_snapshot_json)
		VALUES (v_raid_id, v_merc_id, 'active', v_op_key, v_snapshot);
		SET v_part_id = LAST_INSERT_ID();

		UPDATE efa_item_instances
			SET in_raid_participation_id = v_part_id
			WHERE mercenary_id = v_merc_id
				AND id IN (
					SELECT id FROM (
						WITH RECURSIVE carried_ids AS (
							SELECT id FROM efa_item_instances
							WHERE mercenary_id = v_merc_id AND location_kind = 'equipped'
							UNION ALL
							SELECT i.id FROM efa_item_instances i
							INNER JOIN carried_ids c ON i.parent_item_id = c.id
							WHERE i.mercenary_id = v_merc_id
						)
						SELECT id FROM carried_ids
					) AS t
				);

		SET v_new_version = v_new_version + 1;
		UPDATE efa_shelters SET stash_version = v_new_version WHERE mercenary_id = v_merc_id;
		UPDATE efa_mercenaries SET active_participation_id = v_part_id WHERE id = v_merc_id;

		SET v_results_json = JSON_ARRAY_APPEND(
			v_results_json,
			'$',
			JSON_OBJECT('mercenary_id', v_merc_id, 'participation_id', v_part_id, 'stash_version', v_new_version)
		);
	END LOOP;
	CLOSE cur_members;

	DROP TEMPORARY TABLE IF EXISTS tmp_efa_group_members;
	COMMIT;

	SELECT 'ok' AS result_code, v_raid_id AS raid_id, v_results_json AS participations_json;
END$$

-- Updated finish_participation: archives lost carried items into efa_raid_dropped_items
-- so a surviving teammate can still loot & extract them with the exact same item_id (single-instance ownership)
-- and Stage G insurance can evaluate unlooted items at raid close.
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

	IF v_current_status <> 'active' THEN
		COMMIT;
		SELECT 'ok' AS result_code, v_current_status AS committed_outcome, v_new_version AS stash_version, 1 AS replayed;
		LEAVE proc_body;
	END IF;

	IF p_outcome = 'extracted' THEN
		UPDATE efa_item_instances
			SET in_raid_participation_id = NULL
			WHERE mercenary_id = p_mercenary_id AND in_raid_participation_id = p_participation_id;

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

		-- Archive lost carried items for teammate looting / Stage G insurance before removing from owner's inventory.
		INSERT IGNORE INTO efa_raid_dropped_items (
			item_id, raid_id, original_mercenary_id, original_participation_id, type_id, quantity, durability, max_durability
		)
		SELECT
			id, v_raid_id, mercenary_id, p_participation_id, type_id, quantity, durability, max_durability
		FROM efa_item_instances
		WHERE mercenary_id = p_mercenary_id
			AND in_raid_participation_id = p_participation_id;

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

-- Transfers a specific item_id (taken from a teammate in the same raid, whether teammate is still active or already dead)
-- to the extracting mercenary's stash while preserving the exact primary key id (single-instance ownership across crash recovery!).
CREATE PROCEDURE efa_sp_transfer_raid_item_on_extract(
	IN p_extractor_merc_id BIGINT UNSIGNED,
	IN p_extractor_part_id BIGINT UNSIGNED,
	IN p_item_id BIGINT UNSIGNED,
	IN p_grid_x SMALLINT,
	IN p_grid_y SMALLINT
)
proc_body: BEGIN
	DECLARE v_raid_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_item_part_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_item_raid_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_drop_type VARCHAR(64) DEFAULT NULL;
	DECLARE v_drop_qty INT UNSIGNED DEFAULT 1;
	DECLARE v_drop_dur DECIMAL(10,2) DEFAULT NULL;
	DECLARE v_drop_max DECIMAL(10,2) DEFAULT NULL;
	DECLARE v_drop_claimed BIGINT UNSIGNED DEFAULT NULL;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	SELECT raid_id INTO v_raid_id
		FROM efa_raid_participations
		WHERE id = p_extractor_part_id AND mercenary_id = p_extractor_merc_id
		FOR UPDATE;

	IF v_raid_id IS NULL THEN
		ROLLBACK;
		SELECT 'invalid_extractor' AS result_code;
		LEAVE proc_body;
	END IF;

	-- Case 1: item is still active in efa_item_instances under another participant of the SAME raid.
	SELECT i.in_raid_participation_id, p.raid_id
		INTO v_item_part_id, v_item_raid_id
		FROM efa_item_instances i
		LEFT JOIN efa_raid_participations p ON p.id = i.in_raid_participation_id
		WHERE i.id = p_item_id
		FOR UPDATE;

	IF v_item_part_id IS NOT NULL AND v_item_raid_id = v_raid_id THEN
		UPDATE efa_item_instances
			SET
				mercenary_id = p_extractor_merc_id,
				location_kind = 'stash',
				parent_item_id = NULL,
				equip_slot = NULL,
				grid_x = p_grid_x,
				grid_y = p_grid_y,
				rotated = 0,
				flea_eligible = 0,
				in_raid_participation_id = NULL
			WHERE id = p_item_id;

		UPDATE efa_shelters SET stash_version = stash_version + 1 WHERE mercenary_id = p_extractor_merc_id;
		COMMIT;
		SELECT 'ok' AS result_code, p_item_id AS transferred_item_id;
		LEAVE proc_body;
	END IF;

	-- Case 2: owner already died in this raid and item was archived in efa_raid_dropped_items.
	SELECT type_id, quantity, durability, max_durability, claimed_by_mercenary_id
		INTO v_drop_type, v_drop_qty, v_drop_dur, v_drop_max, v_drop_claimed
		FROM efa_raid_dropped_items
		WHERE item_id = p_item_id AND raid_id = v_raid_id
		FOR UPDATE;

	IF v_drop_type IS NOT NULL AND v_drop_claimed IS NULL THEN
		UPDATE efa_raid_dropped_items
			SET claimed_by_mercenary_id = p_extractor_merc_id
			WHERE item_id = p_item_id;

		INSERT INTO efa_item_instances (
			id, mercenary_id, type_id, location_kind, grid_x, grid_y, rotated, quantity, durability, max_durability, flea_eligible, in_raid_participation_id
		) VALUES (
			p_item_id, p_extractor_merc_id, v_drop_type, 'stash', p_grid_x, p_grid_y, 0, v_drop_qty, v_drop_dur, v_drop_max, 0, NULL
		);

		UPDATE efa_shelters SET stash_version = stash_version + 1 WHERE mercenary_id = p_extractor_merc_id;
		COMMIT;
		SELECT 'ok' AS result_code, p_item_id AS transferred_item_id;
		LEAVE proc_body;
	END IF;

	ROLLBACK;
	SELECT 'item_unavailable' AS result_code, 0 AS transferred_item_id;
END$$

-- Direct personal messaging (answer #85): 7-day retention + offline delivery.
CREATE PROCEDURE efa_sp_send_direct_message(
	IN p_sender_ckey VARCHAR(64),
	IN p_sender_name VARCHAR(64),
	IN p_recipient_ckey VARCHAR(64),
	IN p_body VARCHAR(512)
)
BEGIN
	INSERT INTO efa_direct_messages (sender_ckey, sender_name, recipient_ckey, body, is_read, expires_at)
	VALUES (p_sender_ckey, p_sender_name, p_recipient_ckey, p_body, 0, DATE_ADD(CURRENT_TIMESTAMP, INTERVAL 7 DAY));
	SELECT LAST_INSERT_ID() AS message_id;
END$$

CREATE PROCEDURE efa_sp_fetch_direct_messages(
	IN p_ckey VARCHAR(64),
	IN p_mark_read TINYINT
)
BEGIN
	DELETE FROM efa_direct_messages WHERE expires_at <= CURRENT_TIMESTAMP;

	SELECT
		id,
		sender_ckey,
		sender_name,
		recipient_ckey,
		body,
		is_read,
		DATE_FORMAT(created_at, '%Y-%m-%d %H:%i') AS created_at_str,
		DATE_FORMAT(expires_at, '%Y-%m-%d %H:%i') AS expires_at_str
	FROM efa_direct_messages
	WHERE (recipient_ckey = p_ckey OR sender_ckey = p_ckey)
		AND expires_at > CURRENT_TIMESTAMP
	ORDER BY id ASC
	LIMIT 100;

	IF p_mark_read <> 0 THEN
		UPDATE efa_direct_messages
			SET is_read = 1
			WHERE recipient_ckey = p_ckey AND is_read = 0;
	END IF;
END$$

CREATE PROCEDURE efa_sp_purge_expired_messages()
BEGIN
	DELETE FROM efa_direct_messages WHERE expires_at <= CURRENT_TIMESTAMP;
	SELECT ROW_COUNT() AS purged_count;
END$$

DELIMITER ;
