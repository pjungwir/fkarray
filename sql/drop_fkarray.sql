-- Test fkarray_drop

-- Drop the constraint on products/colors
SELECT fkarray_drop('public', 'products', 'color_ids', 'public', 'colors', 'id');

-- Verify triggers are gone
SELECT count(*) FROM pg_trigger
WHERE tgrelid = 'products'::regclass AND tgname LIKE 'fkarray_%';

SELECT count(*) FROM pg_trigger
WHERE tgrelid = 'colors'::regclass AND tgname LIKE 'fkarray_%';

-- Now we can violate the constraint freely
INSERT INTO products (name, color_ids) VALUES ('anything', '{999}');

-- Drop again should fail
SELECT fkarray_drop('public', 'products', 'color_ids', 'public', 'colors', 'id');

-- Drop with if_exists should succeed
SELECT fkarray_drop('public', 'products', 'color_ids', 'public', 'colors', 'id', true);
