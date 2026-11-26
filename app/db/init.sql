-- Runs once, the first time MariaDB starts with an EMPTY data directory.
CREATE TABLE IF NOT EXISTS orders (
  id   INT PRIMARY KEY AUTO_INCREMENT,
  item VARCHAR(64) NOT NULL
);
INSERT INTO orders (item) VALUES ('welcome-order');
