-- Test DELETE on the referenced table (with no_action, the default)

-- Restore state: shirt has {1,3}, pants has {}
UPDATE products SET color_ids = '{1,3}' WHERE name = 'nice shirt';
UPDATE products SET color_ids = '{3}' WHERE name = 'pants';

-- Deleting an unreferenced color should succeed
-- color 2 (blue) is not referenced by any product now
DELETE FROM colors WHERE id = 2;

-- Deleting a referenced color should fail (no_action)
DELETE FROM colors WHERE id = 1;

-- Verify the color still exists
SELECT * FROM colors ORDER BY id;

-- Verify products are unchanged
SELECT name, color_ids FROM products WHERE name IN ('nice shirt', 'pants') ORDER BY name;
