ALTER TABLE fk_orders
  ADD CONSTRAINT fk_order_customer FOREIGN KEY (tenant_id, customer_id)
  REFERENCES fk_customers (tenant_id, id) ON DELETE RESTRICT;
