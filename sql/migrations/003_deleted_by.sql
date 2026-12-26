-- Schema version 2 to 3: who deleted a character. The resource runs this by itself.

ALTER TABLE `shepherd_characters`
    ADD COLUMN `deleted_by` VARCHAR(80) NULL COMMENT 'player, or the staff member' AFTER `deleted_at`;

UPDATE `shepherd_characters_meta` SET `value` = 3 WHERE `name` = 'schema_version' AND `value` = 2;
