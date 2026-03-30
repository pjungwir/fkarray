-- Test INSERT on the referencing table

-- Valid inserts
INSERT INTO products (name, color_ids) VALUES ('shirt', '{1,2}');
INSERT INTO products (name, color_ids) VALUES ('pants', '{3}');
INSERT INTO products (name, color_ids) VALUES ('hat', '{}');  -- empty array is OK
INSERT INTO products (name, color_ids) VALUES ('scarf', '{1,1}');  -- duplicates are OK

-- NULL array is OK
ALTER TABLE products ALTER COLUMN color_ids DROP NOT NULL;
INSERT INTO products (name, color_ids) VALUES ('belt', NULL);
DELETE FROM products WHERE name = 'belt';
ALTER TABLE products ALTER COLUMN color_ids SET NOT NULL;

-- Verify
SELECT name, color_ids FROM products ORDER BY id;

-- Invalid insert: references non-existent color
INSERT INTO products (name, color_ids) VALUES ('socks', '{1,99}');

-- Invalid insert: all non-existent
INSERT INTO products (name, color_ids) VALUES ('gloves', '{77}');
