ALTER TABLE orders
  ADD UNIQUE KEY uk_payment_no (payment_no),
  MODIFY COLUMN merchant_id BIGINT NOT NULL,
  DROP COLUMN legacy_note;
