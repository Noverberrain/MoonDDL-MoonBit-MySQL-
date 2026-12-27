CREATE TABLE fk_customers (
  tenant_id INT NOT NULL,
  id BIGINT NOT NULL,
  PRIMARY KEY (tenant_id, id)
) ENGINE=InnoDB;

CREATE TABLE fk_orders (
  id BIGINT PRIMARY KEY,
  tenant_id INT,
  customer_id BIGINT
) ENGINE=InnoDB;
