CREATE TABLE di_merchants (
  id BIGINT PRIMARY KEY
) ENGINE=InnoDB;

CREATE TABLE di_orders (
  id BIGINT PRIMARY KEY,
  merchant_id BIGINT,
  payment_no VARCHAR(64),
  status INT,
  INDEX idx_status (status),
  UNIQUE KEY uq_payment (payment_no),
  KEY idx_merchant (merchant_id, status),
  CONSTRAINT fk_merchant FOREIGN KEY (merchant_id) REFERENCES di_merchants (id)
) ENGINE=InnoDB;
