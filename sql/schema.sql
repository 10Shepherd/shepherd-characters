-- shepherd_characters, schema version 3. MySQL 5.7.8+ / 8.x or MariaDB 10.3+.
-- The resource runs this by itself when tables are missing. Safe to run again: it never overwrites data.
-- The resource splits this file on semicolons, so use them only to end a statement.

CREATE TABLE IF NOT EXISTS `shepherd_characters` (
    `uid` INT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'internal, never changes, never reused',
    `character_id` INT UNSIGNED NOT NULL COMMENT 'public ID, from 3000, console can change it',
    `license` VARCHAR(64) NOT NULL,
    `creation_key` CHAR(32) NOT NULL COMMENT 'identifies one creation request',
    `first_name` VARCHAR(50) NOT NULL,
    `last_name` VARCHAR(50) NOT NULL,
    `date_of_birth` DATE NOT NULL,
    `gender` VARCHAR(16) NOT NULL,
    `last_x` DOUBLE NULL,
    `last_y` DOUBLE NULL,
    `last_z` DOUBLE NULL,
    `last_heading` DOUBLE NULL,
    `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `last_played_at` DATETIME NULL,
    `deleted_at` DATETIME NULL COMMENT 'UTC. Deleted characters keep their row and ID',
    `deleted_by` VARCHAR(80) NULL COMMENT 'player, or the staff member',
    PRIMARY KEY (`uid`),
    UNIQUE KEY `uq_character_id` (`character_id`),
    UNIQUE KEY `uq_creation_key` (`creation_key`),
    KEY `ix_license` (`license`, `uid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- next_character_id is the ID sequence. Never lower it.
CREATE TABLE IF NOT EXISTS `shepherd_characters_meta` (
    `name` VARCHAR(32) NOT NULL,
    `value` BIGINT UNSIGNED NOT NULL,
    PRIMARY KEY (`name`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT IGNORE INTO `shepherd_characters_meta` (`name`, `value`) VALUES
    ('schema_version', 3),
    ('next_character_id', 3000);

-- History of console ID changes, so data stored elsewhere under an old ID can be traced.
CREATE TABLE IF NOT EXISTS `shepherd_characters_id_changes` (
    `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
    `uid` INT UNSIGNED NOT NULL,
    `old_id` INT UNSIGNED NOT NULL,
    `new_id` INT UNSIGNED NOT NULL,
    `changed_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    KEY `ix_old_id` (`old_id`),
    CONSTRAINT `fk_shepherd_id_changes_uid` FOREIGN KEY (`uid`)
        REFERENCES `shepherd_characters` (`uid`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
