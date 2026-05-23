CREATE TABLE IF NOT EXISTS `core_evidence_archive` (
  `id`        int(11)      NOT NULL AUTO_INCREMENT,
  `data`      longtext     NOT NULL,
  `timestamp` datetime     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
