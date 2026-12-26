-- Schema version 1 to 2: players can delete characters. The resource runs this by itself.

ALTER TABLE `shepherd_characters`
    ADD COLUMN `deleted_at` DATETIME NULL COMMENT 'UTC. Deleted characters keep their row and ID' AFTER `last_played_at`;

UPDATE `shepherd_characters_meta` SET `value` = 2 WHERE `name` = 'schema_version' AND `value` = 1;
