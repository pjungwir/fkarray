-- Test CASCADE on update

-- Create tables with cascade update
CREATE TABLE categories (
  id    integer PRIMARY KEY,
  name  text NOT NULL
);

CREATE TABLE items (
  id           serial PRIMARY KEY,
  name         text NOT NULL,
  category_ids integer[] NOT NULL DEFAULT '{}'
);

SELECT fkarray_create('public', 'items', 'category_ids', 'public', 'categories', 'id',
                       '{"on_update": "cascade"}');

-- Set up data
INSERT INTO categories VALUES (10, 'electronics'), (20, 'clothing'), (30, 'food');
INSERT INTO items (name, category_ids) VALUES ('Widget', '{10,20}');
INSERT INTO items (name, category_ids) VALUES ('Gadget', '{10,30}');
INSERT INTO items (name, category_ids) VALUES ('Thing', '{20}');

-- Update category PK: 10 -> 100, should cascade
UPDATE categories SET id = 100 WHERE id = 10;

-- Verify: category_ids should still have old value removed
-- (cascade on update removes the old value)
SELECT name, category_ids FROM items ORDER BY id;

-- Delete a category that's still referenced should fail (on_delete=no_action)
DELETE FROM categories WHERE id = 20;

-- Verify categories
SELECT * FROM categories ORDER BY id;
