-- Test fkarray_create

CREATE EXTENSION fkarray;
CREATE EXTENSION intarray;

-- Set up test tables
CREATE TABLE colors (
  id    integer PRIMARY KEY,
  name  text NOT NULL UNIQUE
);

CREATE TABLE products (
  id        serial PRIMARY KEY,
  name      text NOT NULL,
  color_ids integer[] NOT NULL DEFAULT '{}'
);

-- Create an FK array constraint
SELECT fkarray_create('public', 'products', 'color_ids', 'public', 'colors', 'id');

-- Verify triggers were created
SELECT tgname FROM pg_trigger
WHERE tgrelid = 'products'::regclass AND tgname LIKE 'fkarray_%'
ORDER BY tgname;

SELECT tgname FROM pg_trigger
WHERE tgrelid = 'colors'::regclass AND tgname LIKE 'fkarray_%'
ORDER BY tgname;

-- Insert some valid referenced data
INSERT INTO colors VALUES (1, 'red'), (2, 'blue'), (3, 'green');
