-- Test UPDATE on the referencing table

-- Valid update
UPDATE products SET color_ids = '{1,3}' WHERE name = 'shirt';
SELECT name, color_ids FROM products WHERE name = 'shirt';

-- Update to empty array is OK
UPDATE products SET color_ids = '{}' WHERE name = 'pants';
SELECT name, color_ids FROM products WHERE name = 'pants';

-- Invalid update: references non-existent color
UPDATE products SET color_ids = '{1,99}' WHERE name = 'shirt';

-- Updating a non-array column should not trigger a check
UPDATE products SET name = 'nice shirt' WHERE name = 'shirt';
SELECT name, color_ids FROM products WHERE name = 'nice shirt';
