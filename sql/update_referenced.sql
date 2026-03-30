-- Test UPDATE on the referenced table (with no_action)

-- Updating the PK of a referenced color should fail
UPDATE colors SET id = 100 WHERE id = 1;

-- Updating the PK of an unreferenced color should succeed
INSERT INTO colors VALUES (2, 'blue');
UPDATE colors SET id = 20 WHERE id = 2;

-- Verify
SELECT * FROM colors ORDER BY id;

-- Updating a non-PK column should be fine
UPDATE colors SET name = 'crimson' WHERE id = 1;
SELECT * FROM colors ORDER BY id;
