-- EFA Migration 003: Stage E trader (Zavkhoz), personal quests, field/home skills with 10% death penalty,
-- weapon workbench presets, hideout generator/fuel, upgrades, and real-time crafting orders.
-- Target engine: MySQL 8.4+ (InnoDB, utf8mb4_unicode_ci).

ALTER TABLE efa_mercenaries
	ADD COLUMN rubles BIGINT UNSIGNED NOT NULL DEFAULT 50000 AFTER pending_crash_notice,
	ADD COLUMN stage_e_starter_granted TINYINT(1) NOT NULL DEFAULT 0 AFTER rubles;

ALTER TABLE efa_shelters
	ADD COLUMN stash_upgrade_level SMALLINT UNSIGNED NOT NULL DEFAULT 1 AFTER stash_version,
	ADD COLUMN workbench_level SMALLINT UNSIGNED NOT NULL DEFAULT 1 AFTER stash_upgrade_level,
	ADD COLUMN generator_running TINYINT(1) NOT NULL DEFAULT 0 AFTER workbench_level,
	ADD COLUMN fuel_seconds_remaining INT UNSIGNED NOT NULL DEFAULT 0 AFTER generator_running,
	ADD COLUMN last_shelter_tick_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP AFTER fuel_seconds_remaining;

CREATE TABLE IF NOT EXISTS efa_skills (
	mercenary_id BIGINT UNSIGNED NOT NULL,
	skill_id VARCHAR(32) NOT NULL,
	is_field_skill TINYINT(1) NOT NULL DEFAULT 1,
	level INT UNSIGNED NOT NULL DEFAULT 0,
	xp INT UNSIGNED NOT NULL DEFAULT 0,
	level_cost INT UNSIGNED NOT NULL DEFAULT 100,
	updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
	PRIMARY KEY (mercenary_id, skill_id),
	CONSTRAINT fk_efa_skills_merc
		FOREIGN KEY (mercenary_id) REFERENCES efa_mercenaries(id)
		ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS efa_quest_progress (
	mercenary_id BIGINT UNSIGNED NOT NULL,
	quest_id VARCHAR(64) NOT NULL,
	status ENUM('accepted', 'completed') NOT NULL DEFAULT 'accepted',
	progress_count INT UNSIGNED NOT NULL DEFAULT 0,
	target_count INT UNSIGNED NOT NULL DEFAULT 1,
	reward_claimed TINYINT(1) NOT NULL DEFAULT 0,
	accepted_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
	completed_at TIMESTAMP NULL,
	PRIMARY KEY (mercenary_id, quest_id),
	CONSTRAINT fk_efa_quest_merc
		FOREIGN KEY (mercenary_id) REFERENCES efa_mercenaries(id)
		ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS efa_trader_unlocks (
	mercenary_id BIGINT UNSIGNED NOT NULL,
	trader_id VARCHAR(32) NOT NULL,
	offer_id VARCHAR(64) NOT NULL,
	unlocked_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
	PRIMARY KEY (mercenary_id, trader_id, offer_id),
	CONSTRAINT fk_efa_unlocks_merc
		FOREIGN KEY (mercenary_id) REFERENCES efa_mercenaries(id)
		ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS efa_weapon_presets (
	id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
	mercenary_id BIGINT UNSIGNED NOT NULL,
	preset_name VARCHAR(64) NOT NULL,
	base_weapon_type VARCHAR(64) NOT NULL,
	modules_json JSON NOT NULL,
	updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
	UNIQUE KEY uq_efa_preset_merc_name (mercenary_id, preset_name),
	CONSTRAINT fk_efa_preset_merc
		FOREIGN KEY (mercenary_id) REFERENCES efa_mercenaries(id)
		ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS efa_craft_orders (
	mercenary_id BIGINT UNSIGNED NOT NULL,
	station_id VARCHAR(32) NOT NULL,
	recipe_id VARCHAR(64) NOT NULL,
	output_type_id VARCHAR(64) NOT NULL,
	output_qty INT UNSIGNED NOT NULL DEFAULT 1,
	duration_seconds INT UNSIGNED NOT NULL DEFAULT 60,
	progress_seconds INT UNSIGNED NOT NULL DEFAULT 0,
	requires_generator TINYINT(1) NOT NULL DEFAULT 1,
	status ENUM('active', 'ready') NOT NULL DEFAULT 'active',
	started_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
	last_tick_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
	PRIMARY KEY (mercenary_id, station_id),
	CONSTRAINT fk_efa_craft_merc
		FOREIGN KEY (mercenary_id) REFERENCES efa_mercenaries(id)
		ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

DROP PROCEDURE IF EXISTS efa_sp_ensure_profile;
DROP PROCEDURE IF EXISTS efa_sp_apply_death_skill_penalty;
DROP PROCEDURE IF EXISTS efa_sp_accept_quest;
DROP PROCEDURE IF EXISTS efa_sp_complete_quest;
DROP PROCEDURE IF EXISTS efa_sp_save_weapon_preset;
DROP PROCEDURE IF EXISTS efa_sp_toggle_generator;
DROP PROCEDURE IF EXISTS efa_sp_refuel_generator;
DROP PROCEDURE IF EXISTS efa_sp_upgrade_stash;
DROP PROCEDURE IF EXISTS efa_sp_start_craft_order;
DROP PROCEDURE IF EXISTS efa_sp_sync_shelter_time;
DROP PROCEDURE IF EXISTS efa_sp_claim_craft_order;
DROP PROCEDURE IF EXISTS efa_sp_buy_trader_offer;

DELIMITER $$

CREATE PROCEDURE efa_sp_ensure_profile(
	IN p_ckey VARCHAR(64),
	IN p_display_name VARCHAR(64)
)
BEGIN
	DECLARE v_account_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_merc_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_starter_granted TINYINT(1) DEFAULT 0;
	DECLARE v_stage_e_granted TINYINT(1) DEFAULT 0;
	DECLARE v_active_part_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_crash_notice TINYINT(1) DEFAULT 0;
	DECLARE v_rubles BIGINT UNSIGNED DEFAULT 50000;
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
		INSERT INTO efa_mercenaries (account_id, generation, display_name, starter_kit_granted, is_active, rubles, stage_e_starter_granted)
		VALUES (v_account_id, 1, p_display_name, 0, 1, 50000, 0);

		SET v_merc_id = LAST_INSERT_ID();
		SET v_created_now = 1;

		UPDATE efa_accounts
			SET active_mercenary_id = v_merc_id
			WHERE id = v_account_id;

		INSERT INTO efa_shelters (mercenary_id, stash_width, stash_height, stash_version)
		VALUES (v_merc_id, 12, 50, 1);
	END IF;

	SELECT display_name, starter_kit_granted, stage_e_starter_granted, active_participation_id, pending_crash_notice, rubles
		INTO v_display_name, v_starter_granted, v_stage_e_granted, v_active_part_id, v_crash_notice, v_rubles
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

	-- Ensure initial Stage E skills exist (idempotent).
	INSERT IGNORE INTO efa_skills (mercenary_id, skill_id, is_field_skill, level, xp, level_cost) VALUES
		(v_merc_id, 'strength', 1, 1, 0, 100),
		(v_merc_id, 'endurance', 1, 1, 0, 100),
		(v_merc_id, 'search', 1, 1, 0, 100),
		(v_merc_id, 'medicine', 1, 1, 0, 100),
		(v_merc_id, 'charisma', 0, 1, 0, 100),
		(v_merc_id, 'hideout_mgmt', 0, 1, 0, 100),
		(v_merc_id, 'crafting', 0, 1, 0, 100);

	-- Stage E starter hideout kit: 2 starter fuel canisters + base AKSU + 2 optics + grip placed in lower stash rows (y=10..12) so earlier rows stay clear.
	IF v_stage_e_granted = 0 THEN
		INSERT INTO efa_item_instances (mercenary_id, type_id, location_kind, grid_x, grid_y, rotated, quantity, durability, max_durability, flea_eligible) VALUES
			(v_merc_id, 'fuel_canister', 'stash', 0, 10, 0, 1, 100.00, 100.00, 0),
			(v_merc_id, 'fuel_canister', 'stash', 2, 10, 0, 1, 100.00, 100.00, 0),
			(v_merc_id, 'weapon_aksu', 'stash', 4, 10, 0, 1, 95.00, 100.00, 0),
			(v_merc_id, 'mod_optic_reddot', 'stash', 8, 10, 0, 1, NULL, NULL, 0),
			(v_merc_id, 'mod_optic_acog', 'stash', 9, 10, 0, 1, NULL, NULL, 0),
			(v_merc_id, 'mod_grip_angled', 'stash', 10, 10, 0, 1, NULL, NULL, 0),
			(v_merc_id, 'bolts_pack', 'stash', 0, 12, 0, 5, NULL, NULL, 0);

		UPDATE efa_mercenaries
			SET stage_e_starter_granted = 1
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
		v_created_now AS created_now,
		v_active_part_id AS active_participation_id,
		v_crash_notice AS pending_crash_notice,
		v_rubles AS rubles;
END$$

-- Exact author rule (Stage E #4 / answer #67):
-- Death removes 10% of level_cost from every FIELD skill and may drop a level (e.g. 10 + 2 with cost 100 -> 9 + 92).
-- Minimum level is 0 with 0 xp. HOME skills are untouched!
CREATE PROCEDURE efa_sp_apply_death_skill_penalty(
	IN p_mercenary_id BIGINT UNSIGNED
)
BEGIN
	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	UPDATE efa_skills
		SET
			level = CASE
				WHEN xp >= FLOOR(level_cost * 0.10) THEN level
				WHEN level > 0 THEN level - 1
				ELSE 0
			END,
			xp = CASE
				WHEN xp >= FLOOR(level_cost * 0.10) THEN xp - FLOOR(level_cost * 0.10)
				WHEN level > 0 THEN level_cost - (FLOOR(level_cost * 0.10) - xp)
				ELSE 0
			END
		WHERE mercenary_id = p_mercenary_id
			AND is_field_skill = 1;

	COMMIT;
	SELECT ROW_COUNT() AS penalized_skills;
END$$

CREATE PROCEDURE efa_sp_accept_quest(
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_quest_id VARCHAR(64),
	IN p_target_count INT UNSIGNED
)
BEGIN
	INSERT IGNORE INTO efa_quest_progress (mercenary_id, quest_id, status, progress_count, target_count, reward_claimed)
	VALUES (p_mercenary_id, p_quest_id, 'accepted', 0, p_target_count, 0);

	SELECT status, progress_count, target_count, reward_claimed
		FROM efa_quest_progress
		WHERE mercenary_id = p_mercenary_id AND quest_id = p_quest_id;
END$$

CREATE PROCEDURE efa_sp_complete_quest(
	IN p_op_key VARCHAR(64),
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_quest_id VARCHAR(64),
	IN p_required_quest_item VARCHAR(64),
	IN p_reward_rubles BIGINT UNSIGNED,
	IN p_reward_item_type VARCHAR(64),
	IN p_reward_grid_x SMALLINT,
	IN p_reward_grid_y SMALLINT,
	IN p_unlock_trader VARCHAR(32),
	IN p_unlock_offer VARCHAR(64)
)
proc_body: BEGIN
	DECLARE v_status VARCHAR(16) DEFAULT NULL;
	DECLARE v_claimed TINYINT(1) DEFAULT 0;
	DECLARE v_quest_item_row_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_new_version BIGINT UNSIGNED DEFAULT 1;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	SELECT status, reward_claimed
		INTO v_status, v_claimed
		FROM efa_quest_progress
		WHERE mercenary_id = p_mercenary_id AND quest_id = p_quest_id
		FOR UPDATE;

	IF v_status IS NULL THEN
		ROLLBACK;
		SELECT 'quest_not_accepted' AS result_code, 0 AS replayed;
		LEAVE proc_body;
	END IF;

	-- Never grant reward twice!
	IF v_claimed = 1 OR v_status = 'completed' THEN
		COMMIT;
		SELECT 'already_completed' AS result_code, 1 AS replayed;
		LEAVE proc_body;
	END IF;

	IF p_required_quest_item IS NOT NULL AND p_required_quest_item <> '' THEN
		SELECT id
			INTO v_quest_item_row_id
			FROM efa_quest_stash_items
			WHERE mercenary_id = p_mercenary_id AND quest_item_type_id = p_required_quest_item
			ORDER BY id ASC
			LIMIT 1
			FOR UPDATE;

		IF v_quest_item_row_id IS NULL THEN
			ROLLBACK;
			SELECT 'missing_quest_item' AS result_code, 0 AS replayed;
			LEAVE proc_body;
		END IF;

		DELETE FROM efa_quest_stash_items WHERE id = v_quest_item_row_id;
	END IF;

	UPDATE efa_quest_progress
		SET status = 'completed', progress_count = target_count, reward_claimed = 1, completed_at = CURRENT_TIMESTAMP
		WHERE mercenary_id = p_mercenary_id AND quest_id = p_quest_id;

	IF p_reward_rubles > 0 THEN
		UPDATE efa_mercenaries
			SET rubles = rubles + p_reward_rubles
			WHERE id = p_mercenary_id;
	END IF;

	IF p_reward_item_type IS NOT NULL AND p_reward_item_type <> '' AND p_reward_grid_x IS NOT NULL AND p_reward_grid_y IS NOT NULL THEN
		INSERT INTO efa_item_instances (
			mercenary_id, type_id, location_kind, grid_x, grid_y, rotated, quantity, durability, max_durability, flea_eligible
		) VALUES (
			p_mercenary_id, p_reward_item_type, 'stash', p_reward_grid_x, p_reward_grid_y, 0, 1, 100.00, 100.00, 1
		);
	END IF;

	IF p_unlock_trader IS NOT NULL AND p_unlock_trader <> '' AND p_unlock_offer IS NOT NULL AND p_unlock_offer <> '' THEN
		INSERT IGNORE INTO efa_trader_unlocks (mercenary_id, trader_id, offer_id)
		VALUES (p_mercenary_id, p_unlock_trader, p_unlock_offer);
	END IF;

	-- Rewarding charisma (home skill) for completing trader quest.
	UPDATE efa_skills
		SET xp = xp + 25
		WHERE mercenary_id = p_mercenary_id AND skill_id = 'charisma';

	SELECT stash_version + 1 INTO v_new_version FROM efa_shelters WHERE mercenary_id = p_mercenary_id FOR UPDATE;
	UPDATE efa_shelters SET stash_version = v_new_version WHERE mercenary_id = p_mercenary_id;

	COMMIT;
	SELECT 'ok' AS result_code, 0 AS replayed;
END$$

CREATE PROCEDURE efa_sp_save_weapon_preset(
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_preset_name VARCHAR(64),
	IN p_base_weapon_type VARCHAR(64),
	IN p_modules_json JSON
)
BEGIN
	INSERT INTO efa_weapon_presets (mercenary_id, preset_name, base_weapon_type, modules_json)
	VALUES (p_mercenary_id, p_preset_name, p_base_weapon_type, p_modules_json)
	ON DUPLICATE KEY UPDATE
		base_weapon_type = VALUES(base_weapon_type),
		modules_json = VALUES(modules_json),
		updated_at = CURRENT_TIMESTAMP;

	SELECT id, preset_name, base_weapon_type, CAST(modules_json AS CHAR) AS modules_json
		FROM efa_weapon_presets
		WHERE mercenary_id = p_mercenary_id AND preset_name = p_preset_name;
END$$

CREATE PROCEDURE efa_sp_toggle_generator(
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_running TINYINT
)
BEGIN
	DECLARE v_fuel INT UNSIGNED DEFAULT 0;
	DECLARE v_target TINYINT DEFAULT IF(p_running <> 0, 1, 0);

	START TRANSACTION;
	SELECT fuel_seconds_remaining INTO v_fuel FROM efa_shelters WHERE mercenary_id = p_mercenary_id FOR UPDATE;
	IF v_target = 1 AND v_fuel = 0 THEN
		SET v_target = 0;
	END IF;
	UPDATE efa_shelters
		SET generator_running = v_target, last_shelter_tick_at = CURRENT_TIMESTAMP
		WHERE mercenary_id = p_mercenary_id;
	COMMIT;

	SELECT generator_running, fuel_seconds_remaining FROM efa_shelters WHERE mercenary_id = p_mercenary_id;
END$$

CREATE PROCEDURE efa_sp_refuel_generator(
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_fuel_item_id BIGINT UNSIGNED,
	IN p_add_seconds INT UNSIGNED
)
proc_body: BEGIN
	DECLARE v_exists INT DEFAULT 0;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	SELECT COUNT(*)
		INTO v_exists
		FROM efa_item_instances
		WHERE id = p_fuel_item_id
			AND mercenary_id = p_mercenary_id
			AND type_id = 'fuel_canister'
			AND location_kind = 'stash'
			AND in_raid_participation_id IS NULL
		FOR UPDATE;

	IF v_exists = 0 THEN
		ROLLBACK;
		SELECT 'no_fuel_item' AS result_code, 0 AS fuel_seconds_remaining;
		LEAVE proc_body;
	END IF;

	DELETE FROM efa_item_instances WHERE id = p_fuel_item_id;

	UPDATE efa_shelters
		SET
			fuel_seconds_remaining = fuel_seconds_remaining + p_add_seconds,
			stash_version = stash_version + 1,
			last_shelter_tick_at = CURRENT_TIMESTAMP
		WHERE mercenary_id = p_mercenary_id;

	COMMIT;

	SELECT 'ok' AS result_code, fuel_seconds_remaining FROM efa_shelters WHERE mercenary_id = p_mercenary_id;
END$$

CREATE PROCEDURE efa_sp_upgrade_stash(
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_bolts_required INT UNSIGNED,
	IN p_new_height SMALLINT UNSIGNED
)
proc_body: BEGIN
	DECLARE v_current_level SMALLINT UNSIGNED DEFAULT 1;
	DECLARE v_total_bolts INT UNSIGNED DEFAULT 0;
	DECLARE v_remaining INT UNSIGNED DEFAULT p_bolts_required;
	DECLARE v_row_id BIGINT UNSIGNED;
	DECLARE v_row_qty INT UNSIGNED;
	DECLARE v_done INT DEFAULT 0;

	DECLARE cur_bolts CURSOR FOR
		SELECT id, quantity
		FROM efa_item_instances
		WHERE mercenary_id = p_mercenary_id
			AND type_id = 'bolts_pack'
			AND location_kind = 'stash'
			AND in_raid_participation_id IS NULL
		ORDER BY id ASC
		FOR UPDATE;

	DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	SELECT stash_upgrade_level
		INTO v_current_level
		FROM efa_shelters
		WHERE mercenary_id = p_mercenary_id
		FOR UPDATE;

	IF v_current_level >= 2 THEN
		ROLLBACK;
		SELECT 'already_upgraded' AS result_code, v_current_level AS stash_upgrade_level;
		LEAVE proc_body;
	END IF;

	SELECT COALESCE(SUM(quantity), 0)
		INTO v_total_bolts
		FROM efa_item_instances
		WHERE mercenary_id = p_mercenary_id
			AND type_id = 'bolts_pack'
			AND location_kind = 'stash'
			AND in_raid_participation_id IS NULL;

	IF v_total_bolts < p_bolts_required THEN
		ROLLBACK;
		SELECT 'insufficient_materials' AS result_code, v_current_level AS stash_upgrade_level;
		LEAVE proc_body;
	END IF;

	-- Atomically consume the full recipe at start (answer #71).
	OPEN cur_bolts;
	consume_loop: LOOP
		FETCH cur_bolts INTO v_row_id, v_row_qty;
		IF v_done = 1 OR v_remaining = 0 THEN
			LEAVE consume_loop;
		END IF;
		IF v_row_qty <= v_remaining THEN
			DELETE FROM efa_item_instances WHERE id = v_row_id;
			SET v_remaining = v_remaining - v_row_qty;
		ELSE
			UPDATE efa_item_instances SET quantity = v_row_qty - v_remaining WHERE id = v_row_id;
			SET v_remaining = 0;
		END IF;
	END LOOP;
	CLOSE cur_bolts;

	UPDATE efa_shelters
		SET
			stash_upgrade_level = v_current_level + 1,
			stash_height = p_new_height,
			stash_version = stash_version + 1
		WHERE mercenary_id = p_mercenary_id;

	COMMIT;

	SELECT 'ok' AS result_code, stash_upgrade_level, stash_height FROM efa_shelters WHERE mercenary_id = p_mercenary_id;
END$$

CREATE PROCEDURE efa_sp_start_craft_order(
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_station_id VARCHAR(32),
	IN p_recipe_id VARCHAR(64),
	IN p_output_type_id VARCHAR(64),
	IN p_output_qty INT UNSIGNED,
	IN p_duration_seconds INT UNSIGNED,
	IN p_requires_generator TINYINT,
	IN p_material_type_id VARCHAR(64),
	IN p_material_qty INT UNSIGNED
)
proc_body: BEGIN
	DECLARE v_existing_count INT DEFAULT 0;
	DECLARE v_total_mat INT UNSIGNED DEFAULT 0;
	DECLARE v_remaining INT UNSIGNED DEFAULT p_material_qty;
	DECLARE v_row_id BIGINT UNSIGNED;
	DECLARE v_row_qty INT UNSIGNED;
	DECLARE v_done INT DEFAULT 0;

	DECLARE cur_mat CURSOR FOR
		SELECT id, quantity
		FROM efa_item_instances
		WHERE mercenary_id = p_mercenary_id
			AND type_id = p_material_type_id
			AND location_kind = 'stash'
			AND in_raid_participation_id IS NULL
		ORDER BY id ASC
		FOR UPDATE;

	DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	-- Answer #73 & #76: strictly 1 order per station; unclaimed finished output blocks next order.
	SELECT COUNT(*)
		INTO v_existing_count
		FROM efa_craft_orders
		WHERE mercenary_id = p_mercenary_id AND station_id = p_station_id
		FOR UPDATE;

	IF v_existing_count > 0 THEN
		ROLLBACK;
		SELECT 'station_busy' AS result_code;
		LEAVE proc_body;
	END IF;

	IF p_material_qty > 0 THEN
		SELECT COALESCE(SUM(quantity), 0)
			INTO v_total_mat
			FROM efa_item_instances
			WHERE mercenary_id = p_mercenary_id
				AND type_id = p_material_type_id
				AND location_kind = 'stash'
				AND in_raid_participation_id IS NULL;

		IF v_total_mat < p_material_qty THEN
			ROLLBACK;
			SELECT 'insufficient_materials' AS result_code;
			LEAVE proc_body;
		END IF;

		OPEN cur_mat;
		mat_loop: LOOP
			FETCH cur_mat INTO v_row_id, v_row_qty;
			IF v_done = 1 OR v_remaining = 0 THEN
				LEAVE mat_loop;
			END IF;
			IF v_row_qty <= v_remaining THEN
				DELETE FROM efa_item_instances WHERE id = v_row_id;
				SET v_remaining = v_remaining - v_row_qty;
			ELSE
				UPDATE efa_item_instances SET quantity = v_row_qty - v_remaining WHERE id = v_row_id;
				SET v_remaining = 0;
			END IF;
		END LOOP;
		CLOSE cur_mat;
	END IF;

	INSERT INTO efa_craft_orders (
		mercenary_id, station_id, recipe_id, output_type_id, output_qty, duration_seconds, progress_seconds, requires_generator, status
	) VALUES (
		p_mercenary_id, p_station_id, p_recipe_id, p_output_type_id, p_output_qty, p_duration_seconds, 0, IF(p_requires_generator <> 0, 1, 0), 'active'
	);

	UPDATE efa_shelters
		SET stash_version = stash_version + 1, last_shelter_tick_at = CURRENT_TIMESTAMP
		WHERE mercenary_id = p_mercenary_id;

	COMMIT;
	SELECT 'ok' AS result_code;
END$$

-- Advances generator fuel & craft order progress by real wall-clock time + actual raid acceleration (answers #72, #74, #75).
CREATE PROCEDURE efa_sp_sync_shelter_time(
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_extra_raid_seconds INT UNSIGNED
)
BEGIN
	DECLARE v_gen_running TINYINT(1) DEFAULT 0;
	DECLARE v_fuel INT UNSIGNED DEFAULT 0;
	DECLARE v_elapsed INT UNSIGNED DEFAULT 0;
	DECLARE v_powered_sec INT UNSIGNED DEFAULT 0;
	DECLARE v_new_fuel INT UNSIGNED DEFAULT 0;
	DECLARE v_new_gen TINYINT(1) DEFAULT 0;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	SELECT
		generator_running,
		fuel_seconds_remaining,
		GREATEST(0, TIMESTAMPDIFF(SECOND, last_shelter_tick_at, CURRENT_TIMESTAMP))
		INTO v_gen_running, v_fuel, v_elapsed
		FROM efa_shelters
		WHERE mercenary_id = p_mercenary_id
		FOR UPDATE;

	IF v_gen_running = 1 THEN
		SET v_powered_sec = LEAST(v_elapsed, v_fuel);
		SET v_new_fuel = v_fuel - v_powered_sec;
		SET v_new_gen = IF(v_new_fuel > 0, 1, 0);
	ELSE
		SET v_powered_sec = 0;
		SET v_new_fuel = v_fuel;
		SET v_new_gen = 0;
	END IF;

	UPDATE efa_shelters
		SET
			fuel_seconds_remaining = v_new_fuel,
			generator_running = v_new_gen,
			last_shelter_tick_at = CURRENT_TIMESTAMP
		WHERE mercenary_id = p_mercenary_id;

	-- Advance active craft orders: orders requiring generator advance by powered time + raid boost (when fueled);
	-- non-generator orders advance by full wall-clock elapsed + raid boost.
	UPDATE efa_craft_orders
		SET
			progress_seconds = LEAST(
				duration_seconds,
				progress_seconds + CASE
					WHEN requires_generator = 1 THEN v_powered_sec + IF(v_gen_running = 1 AND v_fuel > 0, p_extra_raid_seconds, 0)
					ELSE v_elapsed + p_extra_raid_seconds
				END
			),
			status = CASE
				WHEN progress_seconds + CASE
					WHEN requires_generator = 1 THEN v_powered_sec + IF(v_gen_running = 1 AND v_fuel > 0, p_extra_raid_seconds, 0)
					ELSE v_elapsed + p_extra_raid_seconds
				END >= duration_seconds THEN 'ready'
				ELSE 'active'
			END,
			last_tick_at = CURRENT_TIMESTAMP
		WHERE mercenary_id = p_mercenary_id AND status = 'active';

	COMMIT;

	SELECT generator_running, fuel_seconds_remaining FROM efa_shelters WHERE mercenary_id = p_mercenary_id;
END$$

CREATE PROCEDURE efa_sp_claim_craft_order(
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_station_id VARCHAR(32),
	IN p_grid_x SMALLINT,
	IN p_grid_y SMALLINT
)
proc_body: BEGIN
	DECLARE v_status VARCHAR(16) DEFAULT NULL;
	DECLARE v_out_type VARCHAR(64) DEFAULT NULL;
	DECLARE v_out_qty INT UNSIGNED DEFAULT 1;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	SELECT status, output_type_id, output_qty
		INTO v_status, v_out_type, v_out_qty
		FROM efa_craft_orders
		WHERE mercenary_id = p_mercenary_id AND station_id = p_station_id
		FOR UPDATE;

	IF v_status IS NULL THEN
		ROLLBACK;
		SELECT 'no_order' AS result_code;
		LEAVE proc_body;
	END IF;

	IF v_status <> 'ready' THEN
		ROLLBACK;
		SELECT 'not_ready' AS result_code;
		LEAVE proc_body;
	END IF;

	-- Own hideout production is flea-eligible (flea_eligible = 1).
	INSERT INTO efa_item_instances (
		mercenary_id, type_id, location_kind, grid_x, grid_y, rotated, quantity, durability, max_durability, flea_eligible
	) VALUES (
		p_mercenary_id, v_out_type, 'stash', p_grid_x, p_grid_y, 0, v_out_qty,
		IF(v_out_type = 'medkit_ifak', 400.00, NULL),
		IF(v_out_type = 'medkit_ifak', 400.00, NULL),
		1
	);

	DELETE FROM efa_craft_orders WHERE mercenary_id = p_mercenary_id AND station_id = p_station_id;

	UPDATE efa_skills
		SET xp = xp + 20
		WHERE mercenary_id = p_mercenary_id AND skill_id = 'crafting';

	UPDATE efa_shelters
		SET stash_version = stash_version + 1
		WHERE mercenary_id = p_mercenary_id;

	COMMIT;
	SELECT 'ok' AS result_code, v_out_type AS output_type_id, v_out_qty AS output_qty;
END$$

CREATE PROCEDURE efa_sp_buy_trader_offer(
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_price BIGINT UNSIGNED,
	IN p_item_type_id VARCHAR(64),
	IN p_item_qty INT UNSIGNED,
	IN p_grid_x SMALLINT,
	IN p_grid_y SMALLINT
)
proc_body: BEGIN
	DECLARE v_rubles BIGINT UNSIGNED DEFAULT 0;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	SELECT rubles INTO v_rubles FROM efa_mercenaries WHERE id = p_mercenary_id FOR UPDATE;
	IF v_rubles < p_price THEN
		ROLLBACK;
		SELECT 'insufficient_rubles' AS result_code, v_rubles AS rubles;
		LEAVE proc_body;
	END IF;

	UPDATE efa_mercenaries SET rubles = v_rubles - p_price WHERE id = p_mercenary_id;

	-- Items bought directly from a trader are NOT flea-eligible (flea_eligible = 0).
	INSERT INTO efa_item_instances (
		mercenary_id, type_id, location_kind, grid_x, grid_y, rotated, quantity, durability, max_durability, flea_eligible
	) VALUES (
		p_mercenary_id, p_item_type_id, 'stash', p_grid_x, p_grid_y, 0, p_item_qty,
		IF(p_item_type_id = 'medkit_ifak', 400.00, IF(p_item_type_id = 'weapon_aksu_mod', 100.00, NULL)),
		IF(p_item_type_id = 'medkit_ifak', 400.00, IF(p_item_type_id = 'weapon_aksu_mod', 100.00, NULL)),
		0
	);

	UPDATE efa_shelters SET stash_version = stash_version + 1 WHERE mercenary_id = p_mercenary_id;

	COMMIT;
	SELECT 'ok' AS result_code, (v_rubles - p_price) AS rubles;
END$$

DELIMITER ;
