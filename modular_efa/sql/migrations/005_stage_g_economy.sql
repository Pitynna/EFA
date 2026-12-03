-- EFA Migration 005: Stage G full economy & late-stage systems:
-- per-item insurance (3-day claim, living-bot exclusion), Flea Market (3 listings, 12/24/48h, atomic buy),
-- 24h daily quests, voluntary full character reset (generation-isolated), and trader resale.
-- Target engine: MySQL 8.4+ (InnoDB, utf8mb4_unicode_ci).

ALTER TABLE efa_mercenaries
	ADD COLUMN flea_unlocked TINYINT(1) NOT NULL DEFAULT 0 AFTER stage_e_starter_granted;

ALTER TABLE efa_item_instances
	ADD COLUMN flea_listing_id BIGINT UNSIGNED NULL AFTER in_raid_participation_id,
	ADD KEY idx_efa_items_flea_listing (flea_listing_id);

CREATE TABLE IF NOT EXISTS efa_insurance_policies (
	id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
	mercenary_id BIGINT UNSIGNED NOT NULL,
	item_id BIGINT UNSIGNED NOT NULL,
	type_id VARCHAR(64) NOT NULL,
	quantity INT UNSIGNED NOT NULL DEFAULT 1,
	durability DECIMAL(10,2) NULL,
	max_durability DECIMAL(10,2) NULL,
	premium_paid BIGINT UNSIGNED NOT NULL,
	status ENUM('active', 'pending_return', 'ready_to_claim', 'claimed', 'lost_to_raid', 'expired') NOT NULL DEFAULT 'active',
	lost_in_raid_id BIGINT UNSIGNED NULL,
	return_ready_at TIMESTAMP NULL,
	claim_expires_at TIMESTAMP NULL,
	created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
	KEY idx_efa_ins_merc_status (mercenary_id, status),
	KEY idx_efa_ins_item_status (item_id, status),
	CONSTRAINT fk_efa_ins_merc
		FOREIGN KEY (mercenary_id) REFERENCES efa_mercenaries(id)
		ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS efa_flea_listings (
	id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
	seller_mercenary_id BIGINT UNSIGNED NOT NULL,
	seller_name VARCHAR(64) NOT NULL,
	item_id BIGINT UNSIGNED NOT NULL,
	type_id VARCHAR(64) NOT NULL,
	quantity INT UNSIGNED NOT NULL DEFAULT 1,
	durability DECIMAL(10,2) NULL,
	max_durability DECIMAL(10,2) NULL,
	price BIGINT UNSIGNED NOT NULL,
	duration_hours SMALLINT UNSIGNED NOT NULL,
	status ENUM('active', 'sold', 'cancelled', 'expired') NOT NULL DEFAULT 'active',
	buyer_mercenary_id BIGINT UNSIGNED NULL,
	created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
	expires_at TIMESTAMP NOT NULL,
	sold_at TIMESTAMP NULL,
	KEY idx_efa_flea_status_exp (status, expires_at),
	KEY idx_efa_flea_seller (seller_mercenary_id, status),
	CONSTRAINT fk_efa_flea_seller
		FOREIGN KEY (seller_mercenary_id) REFERENCES efa_mercenaries(id)
		ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS efa_daily_quests (
	id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
	mercenary_id BIGINT UNSIGNED NOT NULL,
	daily_key VARCHAR(64) NOT NULL,
	title VARCHAR(128) NOT NULL,
	target_count INT UNSIGNED NOT NULL DEFAULT 1,
	progress_count INT UNSIGNED NOT NULL DEFAULT 0,
	reward_rubles BIGINT UNSIGNED NOT NULL DEFAULT 15000,
	status ENUM('accepted', 'completed', 'expired') NOT NULL DEFAULT 'accepted',
	accepted_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
	expires_at TIMESTAMP NOT NULL,
	KEY idx_efa_daily_merc (mercenary_id, status, expires_at),
	CONSTRAINT fk_efa_daily_merc
		FOREIGN KEY (mercenary_id) REFERENCES efa_mercenaries(id)
		ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

DROP PROCEDURE IF EXISTS efa_sp_move_item;
DROP PROCEDURE IF EXISTS efa_sp_insure_item;
DROP PROCEDURE IF EXISTS efa_sp_resolve_raid_insurance;
DROP PROCEDURE IF EXISTS efa_sp_sync_insurance;
DROP PROCEDURE IF EXISTS efa_sp_claim_insurance;
DROP PROCEDURE IF EXISTS efa_sp_unlock_flea;
DROP PROCEDURE IF EXISTS efa_sp_sell_item_to_trader;
DROP PROCEDURE IF EXISTS efa_sp_create_flea_listing;
DROP PROCEDURE IF EXISTS efa_sp_expire_flea_listings;
DROP PROCEDURE IF EXISTS efa_sp_cancel_flea_listing;
DROP PROCEDURE IF EXISTS efa_sp_buy_flea_listing;
DROP PROCEDURE IF EXISTS efa_sp_accept_daily_quest;
DROP PROCEDURE IF EXISTS efa_sp_complete_daily_quest;
DROP PROCEDURE IF EXISTS efa_sp_reset_mercenary;

DELIMITER $$

-- Updated move_item: also prevents moving an item currently reserved in an active Flea Market listing.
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
	DECLARE v_item_flea_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_item_slot VARCHAR(32) DEFAULT NULL;
	DECLARE v_item_exists INT DEFAULT 0;
	DECLARE v_parent_exists INT DEFAULT 0;
	DECLARE v_parent_raid_part BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_parent_flea_id BIGINT UNSIGNED DEFAULT NULL;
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

	SELECT COUNT(*), MAX(in_raid_participation_id), MAX(flea_listing_id), MAX(equip_slot)
		INTO v_item_exists, v_item_raid_part, v_item_flea_id, v_item_slot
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

	IF v_item_flea_id IS NOT NULL THEN
		ROLLBACK;
		SELECT 'item_listed_on_flea' AS result_code, v_current_version AS stash_version, 0 AS replayed;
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

		SELECT COUNT(*), MAX(in_raid_participation_id), MAX(flea_listing_id)
			INTO v_parent_exists, v_parent_raid_part, v_parent_flea_id
			FROM efa_item_instances
			WHERE id = p_parent_item_id AND mercenary_id = p_mercenary_id
			FOR UPDATE;

		IF v_parent_exists = 0 THEN
			ROLLBACK;
			SELECT 'parent_not_found' AS result_code, v_current_version AS stash_version, 0 AS replayed;
			LEAVE proc_body;
		END IF;

		IF v_parent_raid_part IS NOT NULL OR v_parent_flea_id IS NOT NULL THEN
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

-- Insure an individual item/module/plate before entering raid.
CREATE PROCEDURE efa_sp_insure_item(
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_item_id BIGINT UNSIGNED,
	IN p_premium BIGINT UNSIGNED
)
proc_body: BEGIN
	DECLARE v_rubles BIGINT UNSIGNED DEFAULT 0;
	DECLARE v_type_id VARCHAR(64) DEFAULT NULL;
	DECLARE v_qty INT UNSIGNED DEFAULT 1;
	DECLARE v_dur DECIMAL(10,2) DEFAULT NULL;
	DECLARE v_max_dur DECIMAL(10,2) DEFAULT NULL;
	DECLARE v_raid_part BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_flea_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_existing INT DEFAULT 0;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	SELECT rubles INTO v_rubles FROM efa_mercenaries WHERE id = p_mercenary_id FOR UPDATE;
	IF v_rubles < p_premium THEN
		ROLLBACK;
		SELECT 'insufficient_rubles' AS result_code, 0 AS policy_id, v_rubles AS rubles;
		LEAVE proc_body;
	END IF;

	SELECT type_id, quantity, durability, max_durability, in_raid_participation_id, flea_listing_id
		INTO v_type_id, v_qty, v_dur, v_max_dur, v_raid_part, v_flea_id
		FROM efa_item_instances
		WHERE id = p_item_id AND mercenary_id = p_mercenary_id
		FOR UPDATE;

	IF v_type_id IS NULL THEN
		ROLLBACK;
		SELECT 'item_not_found' AS result_code, 0 AS policy_id, v_rubles AS rubles;
		LEAVE proc_body;
	END IF;

	IF v_raid_part IS NOT NULL OR v_flea_id IS NOT NULL THEN
		ROLLBACK;
		SELECT 'item_locked' AS result_code, 0 AS policy_id, v_rubles AS rubles;
		LEAVE proc_body;
	END IF;

	SELECT COUNT(*) INTO v_existing
		FROM efa_insurance_policies
		WHERE item_id = p_item_id AND status = 'active'
		FOR UPDATE;

	IF v_existing > 0 THEN
		ROLLBACK;
		SELECT 'already_insured' AS result_code, 0 AS policy_id, v_rubles AS rubles;
		LEAVE proc_body;
	END IF;

	UPDATE efa_mercenaries SET rubles = v_rubles - p_premium WHERE id = p_mercenary_id;

	INSERT INTO efa_insurance_policies (
		mercenary_id, item_id, type_id, quantity, durability, max_durability, premium_paid, status
	) VALUES (
		p_mercenary_id, p_item_id, v_type_id, v_qty, v_dur, v_max_dur, p_premium, 'active'
	);

	COMMIT;
	SELECT 'ok' AS result_code, LAST_INSERT_ID() AS policy_id, (v_rubles - p_premium) AS rubles;
END$$

-- Evaluates all insured items dropped in a closing raid.
-- Excludes items looted out by players (claimed_by_mercenary_id IS NOT NULL)
-- and items still held by a living bot at raid close (held_by_living_bot = 1, answer #77).
CREATE PROCEDURE efa_sp_resolve_raid_insurance(
	IN p_raid_id BIGINT UNSIGNED,
	IN p_wait_seconds INT UNSIGNED,
	IN p_return_chance_pct INT UNSIGNED
)
BEGIN
	DECLARE v_returned INT DEFAULT 0;
	DECLARE v_lost INT DEFAULT 0;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	-- Mark insured items carried out by players or held by living bots as permanently lost.
	UPDATE efa_insurance_policies p
		INNER JOIN efa_raid_dropped_items d ON d.item_id = p.item_id AND d.raid_id = p_raid_id
		SET
			p.status = 'lost_to_raid',
			p.lost_in_raid_id = p_raid_id
		WHERE p.status = 'active'
			AND (d.claimed_by_mercenary_id IS NOT NULL OR d.held_by_living_bot = 1);
	SET v_lost = ROW_COUNT();

	-- Probabilistic return for remaining unlooted insured items (3-day claim window starts AFTER notification, answer #78).
	UPDATE efa_insurance_policies p
		INNER JOIN efa_raid_dropped_items d ON d.item_id = p.item_id AND d.raid_id = p_raid_id
		SET
			p.lost_in_raid_id = p_raid_id,
			p.status = IF(FLOOR(RAND() * 100) < p_return_chance_pct, IF(p_wait_seconds = 0, 'ready_to_claim', 'pending_return'), 'lost_to_raid'),
			p.return_ready_at = DATE_ADD(CURRENT_TIMESTAMP, INTERVAL p_wait_seconds SECOND),
			p.claim_expires_at = DATE_ADD(DATE_ADD(CURRENT_TIMESTAMP, INTERVAL p_wait_seconds SECOND), INTERVAL 3 DAY)
		WHERE p.status = 'active'
			AND d.claimed_by_mercenary_id IS NULL
			AND d.held_by_living_bot = 0;

	SELECT COUNT(*) INTO v_returned
		FROM efa_insurance_policies
		WHERE lost_in_raid_id = p_raid_id AND status IN ('pending_return', 'ready_to_claim');

	COMMIT;
	SELECT v_returned AS scheduled_returns, v_lost AS excluded_lost;
END$$

CREATE PROCEDURE efa_sp_sync_insurance(
	IN p_mercenary_id BIGINT UNSIGNED
)
BEGIN
	UPDATE efa_insurance_policies
		SET status = 'ready_to_claim'
		WHERE mercenary_id = p_mercenary_id
			AND status = 'pending_return'
			AND return_ready_at <= CURRENT_TIMESTAMP;

	UPDATE efa_insurance_policies
		SET status = 'expired'
		WHERE mercenary_id = p_mercenary_id
			AND status = 'ready_to_claim'
			AND claim_expires_at <= CURRENT_TIMESTAMP;

	SELECT
		id,
		item_id,
		type_id,
		quantity,
		CAST(durability AS DOUBLE) AS durability,
		CAST(max_durability AS DOUBLE) AS max_durability,
		status,
		DATE_FORMAT(return_ready_at, '%Y-%m-%d %H:%i') AS return_ready_str,
		DATE_FORMAT(claim_expires_at, '%Y-%m-%d %H:%i') AS claim_expires_str
	FROM efa_insurance_policies
	WHERE mercenary_id = p_mercenary_id
		AND status IN ('active', 'pending_return', 'ready_to_claim')
	ORDER BY id DESC;
END$$

CREATE PROCEDURE efa_sp_claim_insurance(
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_policy_id BIGINT UNSIGNED,
	IN p_grid_x SMALLINT,
	IN p_grid_y SMALLINT
)
proc_body: BEGIN
	DECLARE v_status VARCHAR(32) DEFAULT NULL;
	DECLARE v_item_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_type_id VARCHAR(64) DEFAULT NULL;
	DECLARE v_qty INT UNSIGNED DEFAULT 1;
	DECLARE v_dur DECIMAL(10,2) DEFAULT NULL;
	DECLARE v_max_dur DECIMAL(10,2) DEFAULT NULL;
	DECLARE v_expires TIMESTAMP DEFAULT NULL;
	DECLARE v_item_exists INT DEFAULT 0;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	SELECT status, item_id, type_id, quantity, durability, max_durability, claim_expires_at
		INTO v_status, v_item_id, v_type_id, v_qty, v_dur, v_max_dur, v_expires
		FROM efa_insurance_policies
		WHERE id = p_policy_id AND mercenary_id = p_mercenary_id
		FOR UPDATE;

	IF v_status IS NULL THEN
		ROLLBACK;
		SELECT 'policy_not_found' AS result_code;
		LEAVE proc_body;
	END IF;

	IF v_status <> 'ready_to_claim' THEN
		ROLLBACK;
		SELECT 'not_ready' AS result_code;
		LEAVE proc_body;
	END IF;

	IF v_expires IS NOT NULL AND v_expires <= CURRENT_TIMESTAMP THEN
		UPDATE efa_insurance_policies SET status = 'expired' WHERE id = p_policy_id;
		COMMIT;
		SELECT 'expired' AS result_code;
		LEAVE proc_body;
	END IF;

	-- Single-instance ownership safety: if item_id already exists anywhere in efa_item_instances, refuse duplicate!
	SELECT COUNT(*) INTO v_item_exists FROM efa_item_instances WHERE id = v_item_id FOR UPDATE;
	IF v_item_exists > 0 THEN
		UPDATE efa_insurance_policies SET status = 'lost_to_raid' WHERE id = p_policy_id;
		COMMIT;
		SELECT 'already_owned_elsewhere' AS result_code;
		LEAVE proc_body;
	END IF;

	INSERT INTO efa_item_instances (
		id, mercenary_id, type_id, location_kind, grid_x, grid_y, rotated, quantity, durability, max_durability, flea_eligible
	) VALUES (
		v_item_id, p_mercenary_id, v_type_id, 'stash', p_grid_x, p_grid_y, 0, v_qty, v_dur, v_max_dur, 0
	);

	UPDATE efa_insurance_policies SET status = 'claimed' WHERE id = p_policy_id;
	UPDATE efa_shelters SET stash_version = stash_version + 1 WHERE mercenary_id = p_mercenary_id;

	COMMIT;
	SELECT 'ok' AS result_code, v_item_id AS returned_item_id;
END$$

CREATE PROCEDURE efa_sp_unlock_flea(
	IN p_mercenary_id BIGINT UNSIGNED
)
BEGIN
	UPDATE efa_mercenaries SET flea_unlocked = 1 WHERE id = p_mercenary_id;
	SELECT 'ok' AS result_code;
END$$

-- Ordinary trader (Zavkhoz) buys suitable items even if saved in secure container on death (flea_eligible = 0, answer #79).
CREATE PROCEDURE efa_sp_sell_item_to_trader(
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_item_id BIGINT UNSIGNED,
	IN p_payout BIGINT UNSIGNED
)
proc_body: BEGIN
	DECLARE v_exists INT DEFAULT 0;
	DECLARE v_raid_part BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_flea_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_slot VARCHAR(32) DEFAULT NULL;
	DECLARE v_children INT DEFAULT 0;
	DECLARE v_rubles BIGINT UNSIGNED DEFAULT 0;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	SELECT COUNT(*), MAX(in_raid_participation_id), MAX(flea_listing_id), MAX(equip_slot)
		INTO v_exists, v_raid_part, v_flea_id, v_slot
		FROM efa_item_instances
		WHERE id = p_item_id AND mercenary_id = p_mercenary_id
		FOR UPDATE;

	IF v_exists = 0 THEN
		ROLLBACK;
		SELECT 'item_not_found' AS result_code, 0 AS rubles;
		LEAVE proc_body;
	END IF;

	IF v_raid_part IS NOT NULL OR v_flea_id IS NOT NULL OR v_slot = 'secure' THEN
		ROLLBACK;
		SELECT 'item_locked' AS result_code, 0 AS rubles;
		LEAVE proc_body;
	END IF;

	SELECT COUNT(*) INTO v_children FROM efa_item_instances WHERE parent_item_id = p_item_id;
	IF v_children > 0 THEN
		ROLLBACK;
		SELECT 'container_not_empty' AS result_code, 0 AS rubles;
		LEAVE proc_body;
	END IF;

	DELETE FROM efa_item_instances WHERE id = p_item_id AND mercenary_id = p_mercenary_id;
	UPDATE efa_mercenaries SET rubles = rubles + p_payout WHERE id = p_mercenary_id;
	SELECT rubles INTO v_rubles FROM efa_mercenaries WHERE id = p_mercenary_id;
	UPDATE efa_shelters SET stash_version = stash_version + 1 WHERE mercenary_id = p_mercenary_id;

	COMMIT;
	SELECT 'ok' AS result_code, v_rubles AS rubles;
END$$

-- Flea Market: 3 active listings max, 12h/24h/48h expiry, reserves exact item instance (answers #80, #89).
CREATE PROCEDURE efa_sp_create_flea_listing(
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_item_id BIGINT UNSIGNED,
	IN p_price BIGINT UNSIGNED,
	IN p_duration_hours SMALLINT UNSIGNED
)
proc_body: BEGIN
	DECLARE v_flea_unlocked TINYINT(1) DEFAULT 0;
	DECLARE v_seller_name VARCHAR(64) DEFAULT '';
	DECLARE v_active_count INT DEFAULT 0;
	DECLARE v_type_id VARCHAR(64) DEFAULT NULL;
	DECLARE v_loc VARCHAR(16) DEFAULT NULL;
	DECLARE v_qty INT UNSIGNED DEFAULT 1;
	DECLARE v_dur DECIMAL(10,2) DEFAULT NULL;
	DECLARE v_max_dur DECIMAL(10,2) DEFAULT NULL;
	DECLARE v_flea_elig TINYINT(1) DEFAULT 0;
	DECLARE v_raid_part BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_flea_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_listing_id BIGINT UNSIGNED DEFAULT NULL;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	IF p_duration_hours NOT IN (12, 24, 48) THEN
		SELECT 'invalid_duration' AS result_code, 0 AS listing_id;
		LEAVE proc_body;
	END IF;

	IF p_price < 1 THEN
		SELECT 'invalid_price' AS result_code, 0 AS listing_id;
		LEAVE proc_body;
	END IF;

	START TRANSACTION;

	SELECT flea_unlocked, display_name
		INTO v_flea_unlocked, v_seller_name
		FROM efa_mercenaries
		WHERE id = p_mercenary_id
		FOR UPDATE;

	IF v_flea_unlocked = 0 THEN
		ROLLBACK;
		SELECT 'flea_locked' AS result_code, 0 AS listing_id;
		LEAVE proc_body;
	END IF;

	SELECT COUNT(*) INTO v_active_count
		FROM efa_flea_listings
		WHERE seller_mercenary_id = p_mercenary_id AND status = 'active' AND expires_at > CURRENT_TIMESTAMP
		FOR UPDATE;

	IF v_active_count >= 3 THEN
		ROLLBACK;
		SELECT 'listing_limit_reached' AS result_code, 0 AS listing_id;
		LEAVE proc_body;
	END IF;

	SELECT type_id, location_kind, quantity, durability, max_durability, flea_eligible, in_raid_participation_id, flea_listing_id
		INTO v_type_id, v_loc, v_qty, v_dur, v_max_dur, v_flea_elig, v_raid_part, v_flea_id
		FROM efa_item_instances
		WHERE id = p_item_id AND mercenary_id = p_mercenary_id
		FOR UPDATE;

	IF v_type_id IS NULL THEN
		ROLLBACK;
		SELECT 'item_not_found' AS result_code, 0 AS listing_id;
		LEAVE proc_body;
	END IF;

	IF v_loc <> 'stash' OR v_raid_part IS NOT NULL OR v_flea_id IS NOT NULL THEN
		ROLLBACK;
		SELECT 'item_unavailable' AS result_code, 0 AS listing_id;
		LEAVE proc_body;
	END IF;

	IF v_flea_elig = 0 THEN
		ROLLBACK;
		SELECT 'not_flea_eligible' AS result_code, 0 AS listing_id;
		LEAVE proc_body;
	END IF;

	INSERT INTO efa_flea_listings (
		seller_mercenary_id, seller_name, item_id, type_id, quantity, durability, max_durability, price, duration_hours, status, expires_at
	) VALUES (
		p_mercenary_id, v_seller_name, p_item_id, v_type_id, v_qty, v_dur, v_max_dur, p_price, p_duration_hours, 'active',
		DATE_ADD(CURRENT_TIMESTAMP, INTERVAL p_duration_hours HOUR)
	);
	SET v_listing_id = LAST_INSERT_ID();

	UPDATE efa_item_instances SET flea_listing_id = v_listing_id WHERE id = p_item_id;
	UPDATE efa_shelters SET stash_version = stash_version + 1 WHERE mercenary_id = p_mercenary_id;

	COMMIT;
	SELECT 'ok' AS result_code, v_listing_id AS listing_id;
END$$

CREATE PROCEDURE efa_sp_expire_flea_listings()
BEGIN
	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	UPDATE efa_item_instances i
		INNER JOIN efa_flea_listings l ON l.item_id = i.id AND l.id = i.flea_listing_id
		SET i.flea_listing_id = NULL
		WHERE l.status = 'active' AND l.expires_at <= CURRENT_TIMESTAMP;

	UPDATE efa_flea_listings
		SET status = 'expired'
		WHERE status = 'active' AND expires_at <= CURRENT_TIMESTAMP;

	COMMIT;
	SELECT ROW_COUNT() AS expired_count;
END$$

CREATE PROCEDURE efa_sp_cancel_flea_listing(
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_listing_id BIGINT UNSIGNED
)
proc_body: BEGIN
	DECLARE v_status VARCHAR(16) DEFAULT NULL;
	DECLARE v_item_id BIGINT UNSIGNED DEFAULT NULL;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	SELECT status, item_id
		INTO v_status, v_item_id
		FROM efa_flea_listings
		WHERE id = p_listing_id AND seller_mercenary_id = p_mercenary_id
		FOR UPDATE;

	IF v_status IS NULL OR v_status <> 'active' THEN
		ROLLBACK;
		SELECT 'not_active' AS result_code;
		LEAVE proc_body;
	END IF;

	UPDATE efa_item_instances SET flea_listing_id = NULL WHERE id = v_item_id AND mercenary_id = p_mercenary_id;
	UPDATE efa_flea_listings SET status = 'cancelled' WHERE id = p_listing_id;
	UPDATE efa_shelters SET stash_version = stash_version + 1 WHERE mercenary_id = p_mercenary_id;

	COMMIT;
	SELECT 'ok' AS result_code;
END$$

-- Atomic Flea Market purchase with strict concurrency & idempotency (answer #90).
-- Second buyer gets 'already_sold' ("Товар уже продан"); winner retry returns 'ok' replayed=1 without double charge.
CREATE PROCEDURE efa_sp_buy_flea_listing(
	IN p_op_key VARCHAR(64),
	IN p_buyer_merc_id BIGINT UNSIGNED,
	IN p_listing_id BIGINT UNSIGNED,
	IN p_grid_x SMALLINT,
	IN p_grid_y SMALLINT
)
proc_body: BEGIN
	DECLARE v_existing_ver BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_seller_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_item_id BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_price BIGINT UNSIGNED DEFAULT 0;
	DECLARE v_status VARCHAR(16) DEFAULT NULL;
	DECLARE v_expires TIMESTAMP DEFAULT NULL;
	DECLARE v_buyer_rubles BIGINT UNSIGNED DEFAULT 0;
	DECLARE v_buyer_unlocked TINYINT(1) DEFAULT 0;
	DECLARE v_first_id BIGINT UNSIGNED;
	DECLARE v_second_id BIGINT UNSIGNED;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	IF p_op_key IS NOT NULL AND p_op_key <> '' THEN
		SELECT result_version INTO v_existing_ver
			FROM efa_idempotency_ops
			WHERE op_key = p_op_key AND mercenary_id = p_buyer_merc_id
			FOR UPDATE;
		IF v_existing_ver IS NOT NULL THEN
			COMMIT;
			SELECT 'ok' AS result_code, 1 AS replayed, 0 AS item_id;
			LEAVE proc_body;
		END IF;
	END IF;

	SELECT seller_mercenary_id, item_id, price, status, expires_at
		INTO v_seller_id, v_item_id, v_price, v_status, v_expires
		FROM efa_flea_listings
		WHERE id = p_listing_id
		FOR UPDATE;

	IF v_status IS NULL OR v_status <> 'active' OR v_expires <= CURRENT_TIMESTAMP THEN
		ROLLBACK;
		SELECT 'already_sold' AS result_code, 0 AS replayed, 0 AS item_id;
		LEAVE proc_body;
	END IF;

	IF v_seller_id = p_buyer_merc_id THEN
		ROLLBACK;
		SELECT 'own_listing' AS result_code, 0 AS replayed, 0 AS item_id;
		LEAVE proc_body;
	END IF;

	-- Lock buyer and seller in ascending ID order to prevent deadlocks.
	SET v_first_id = LEAST(p_buyer_merc_id, v_seller_id);
	SET v_second_id = GREATEST(p_buyer_merc_id, v_seller_id);
	SELECT id INTO v_first_id FROM efa_mercenaries WHERE id = v_first_id FOR UPDATE;
	SELECT id INTO v_second_id FROM efa_mercenaries WHERE id = v_second_id FOR UPDATE;

	SELECT rubles, flea_unlocked
		INTO v_buyer_rubles, v_buyer_unlocked
		FROM efa_mercenaries
		WHERE id = p_buyer_merc_id;

	IF v_buyer_unlocked = 0 THEN
		ROLLBACK;
		SELECT 'flea_locked' AS result_code, 0 AS replayed, 0 AS item_id;
		LEAVE proc_body;
	END IF;

	IF v_buyer_rubles < v_price THEN
		ROLLBACK;
		SELECT 'insufficient_rubles' AS result_code, 0 AS replayed, 0 AS item_id;
		LEAVE proc_body;
	END IF;

	UPDATE efa_mercenaries SET rubles = rubles - v_price WHERE id = p_buyer_merc_id;
	UPDATE efa_mercenaries SET rubles = rubles + v_price WHERE id = v_seller_id;

	-- Transfer exact single item instance to buyer's stash with flea_eligible = 0.
	UPDATE efa_item_instances
		SET
			mercenary_id = p_buyer_merc_id,
			location_kind = 'stash',
			parent_item_id = NULL,
			equip_slot = NULL,
			grid_x = p_grid_x,
			grid_y = p_grid_y,
			rotated = 0,
			flea_eligible = 0,
			flea_listing_id = NULL
		WHERE id = v_item_id AND mercenary_id = v_seller_id AND flea_listing_id = p_listing_id;

	UPDATE efa_flea_listings
		SET status = 'sold', buyer_mercenary_id = p_buyer_merc_id, sold_at = CURRENT_TIMESTAMP
		WHERE id = p_listing_id;

	UPDATE efa_shelters SET stash_version = stash_version + 1 WHERE mercenary_id IN (p_buyer_merc_id, v_seller_id);

	IF p_op_key IS NOT NULL AND p_op_key <> '' THEN
		INSERT INTO efa_idempotency_ops (op_key, mercenary_id, op_type, status, result_version)
		VALUES (p_op_key, p_buyer_merc_id, 'flea_buy', 'ok', 1);
	END IF;

	COMMIT;
	SELECT 'ok' AS result_code, 0 AS replayed, v_item_id AS item_id;
END$$

-- 24-hour personal daily quests anchored at server-accepted timestamp (answers #62 & #63).
CREATE PROCEDURE efa_sp_accept_daily_quest(
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_daily_key VARCHAR(64),
	IN p_title VARCHAR(128),
	IN p_target_count INT UNSIGNED,
	IN p_reward_rubles BIGINT UNSIGNED
)
proc_body: BEGIN
	DECLARE v_existing_id BIGINT UNSIGNED DEFAULT NULL;

	UPDATE efa_daily_quests
		SET status = 'expired'
		WHERE mercenary_id = p_mercenary_id AND status = 'accepted' AND expires_at <= CURRENT_TIMESTAMP;

	SELECT id INTO v_existing_id
		FROM efa_daily_quests
		WHERE mercenary_id = p_mercenary_id AND daily_key = p_daily_key AND status = 'accepted'
		LIMIT 1;

	IF v_existing_id IS NOT NULL THEN
		SELECT 'already_accepted' AS result_code, v_existing_id AS daily_id;
		LEAVE proc_body;
	END IF;

	INSERT INTO efa_daily_quests (mercenary_id, daily_key, title, target_count, progress_count, reward_rubles, status, expires_at)
	VALUES (p_mercenary_id, p_daily_key, p_title, p_target_count, 0, p_reward_rubles, 'accepted', DATE_ADD(CURRENT_TIMESTAMP, INTERVAL 24 HOUR));

	SELECT 'ok' AS result_code, LAST_INSERT_ID() AS daily_id;
END$$

CREATE PROCEDURE efa_sp_complete_daily_quest(
	IN p_mercenary_id BIGINT UNSIGNED,
	IN p_daily_id BIGINT UNSIGNED
)
proc_body: BEGIN
	DECLARE v_status VARCHAR(16) DEFAULT NULL;
	DECLARE v_expires TIMESTAMP DEFAULT NULL;
	DECLARE v_reward BIGINT UNSIGNED DEFAULT 0;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	SELECT status, expires_at, reward_rubles
		INTO v_status, v_expires, v_reward
		FROM efa_daily_quests
		WHERE id = p_daily_id AND mercenary_id = p_mercenary_id
		FOR UPDATE;

	IF v_status IS NULL OR v_status <> 'accepted' THEN
		ROLLBACK;
		SELECT 'not_active' AS result_code;
		LEAVE proc_body;
	END IF;

	IF v_expires <= CURRENT_TIMESTAMP THEN
		UPDATE efa_daily_quests SET status = 'expired' WHERE id = p_daily_id;
		COMMIT;
		SELECT 'expired' AS result_code;
		LEAVE proc_body;
	END IF;

	UPDATE efa_daily_quests SET status = 'completed', progress_count = target_count WHERE id = p_daily_id;
	UPDATE efa_mercenaries SET rubles = rubles + v_reward WHERE id = p_mercenary_id;

	COMMIT;
	SELECT 'ok' AS result_code, v_reward AS reward_rubles;
END$$

-- Voluntary full EFA character reset (answers #6 & #7):
-- allowed ONLY in shelter (no active raid) after closing all active flea listings;
-- spawns a clean next-generation mercenary_id so old insurance/craft/flea timers never bleed into the new character.
CREATE PROCEDURE efa_sp_reset_mercenary(
	IN p_account_id BIGINT UNSIGNED,
	IN p_mercenary_id BIGINT UNSIGNED
)
proc_body: BEGIN
	DECLARE v_active_part BIGINT UNSIGNED DEFAULT NULL;
	DECLARE v_open_flea INT DEFAULT 0;
	DECLARE v_old_gen INT UNSIGNED DEFAULT 1;
	DECLARE v_display_name VARCHAR(64) DEFAULT '';
	DECLARE v_new_merc_id BIGINT UNSIGNED DEFAULT NULL;

	DECLARE EXIT HANDLER FOR SQLEXCEPTION
	BEGIN
		ROLLBACK;
		RESIGNAL;
	END;

	START TRANSACTION;

	SELECT active_participation_id, generation, display_name
		INTO v_active_part, v_old_gen, v_display_name
		FROM efa_mercenaries
		WHERE id = p_mercenary_id AND account_id = p_account_id AND is_active = 1
		FOR UPDATE;

	IF v_display_name = '' THEN
		ROLLBACK;
		SELECT 'mercenary_not_found' AS result_code, 0 AS new_mercenary_id;
		LEAVE proc_body;
	END IF;

	IF v_active_part IS NOT NULL THEN
		ROLLBACK;
		SELECT 'in_active_raid' AS result_code, 0 AS new_mercenary_id;
		LEAVE proc_body;
	END IF;

	SELECT COUNT(*) INTO v_open_flea
		FROM efa_flea_listings
		WHERE seller_mercenary_id = p_mercenary_id AND status = 'active' AND expires_at > CURRENT_TIMESTAMP
		FOR UPDATE;

	IF v_open_flea > 0 THEN
		ROLLBACK;
		SELECT 'open_deals_exist' AS result_code, 0 AS new_mercenary_id;
		LEAVE proc_body;
	END IF;

	-- Retire all old policies & craft orders cleanly under the deactivated mercenary_id.
	UPDATE efa_insurance_policies
		SET status = 'expired'
		WHERE mercenary_id = p_mercenary_id AND status IN ('active', 'pending_return', 'ready_to_claim');

	DELETE FROM efa_craft_orders WHERE mercenary_id = p_mercenary_id;
	UPDATE efa_daily_quests SET status = 'expired' WHERE mercenary_id = p_mercenary_id AND status = 'accepted';

	UPDATE efa_mercenaries SET is_active = 0 WHERE id = p_mercenary_id;

	INSERT INTO efa_mercenaries (account_id, generation, display_name, starter_kit_granted, stage_e_starter_granted, is_active, rubles, flea_unlocked)
	VALUES (p_account_id, v_old_gen + 1, v_display_name, 0, 0, 1, 50000, 0);
	SET v_new_merc_id = LAST_INSERT_ID();

	INSERT INTO efa_shelters (mercenary_id, stash_width, stash_height, stash_version)
	VALUES (v_new_merc_id, 12, 50, 1);

	UPDATE efa_accounts SET active_mercenary_id = v_new_merc_id WHERE id = p_account_id;

	COMMIT;
	SELECT 'ok' AS result_code, v_new_merc_id AS new_mercenary_id, (v_old_gen + 1) AS new_generation;
END$$

DELIMITER ;
