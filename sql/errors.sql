-- Test error conditions in fkarray_create

-- Non-existent referencing table
SELECT fkarray_create('public', 'nonexistent', 'col', 'public', 'colors', 'id');

-- Non-existent referencing column
SELECT fkarray_create('public', 'products', 'nonexistent', 'public', 'colors', 'id');

-- Non-existent referenced table
SELECT fkarray_create('public', 'products', 'color_ids', 'public', 'nonexistent', 'id');

-- Non-existent referenced column
SELECT fkarray_create('public', 'products', 'color_ids', 'public', 'colors', 'nonexistent');

-- Referencing column is not an array
CREATE TABLE bad_fk (
  id    serial PRIMARY KEY,
  val   integer
);
SELECT fkarray_create('public', 'bad_fk', 'val', 'public', 'colors', 'id');

-- Type mismatch
CREATE TABLE bad_fk2 (
  id    serial PRIMARY KEY,
  vals  text[]
);
SELECT fkarray_create('public', 'bad_fk2', 'vals', 'public', 'colors', 'id');

-- No unique index on referenced column
CREATE TABLE no_unique (
  id    integer,
  val   integer
);
CREATE TABLE ref_no_unique (
  id    serial PRIMARY KEY,
  vals  integer[]
);
SELECT fkarray_create('public', 'ref_no_unique', 'vals', 'public', 'no_unique', 'id');

-- Invalid on_delete value
SELECT fkarray_create('public', 'products', 'color_ids', 'public', 'colors', 'id',
                       '{"on_delete": "restrict"}');

-- Invalid on_update value
SELECT fkarray_create('public', 'products', 'color_ids', 'public', 'colors', 'id',
                       '{"on_update": "set_null"}');

-- Unknown option key
SELECT fkarray_create('public', 'products', 'color_ids', 'public', 'colors', 'id',
                       '{"on_delete": "cascade", "bogus": true}');

-- Null parameters in fkarray_create
SELECT fkarray_create(NULL, 'products', 'color_ids', 'public', 'colors', 'id');
SELECT fkarray_create('public', NULL, 'color_ids', 'public', 'colors', 'id');
SELECT fkarray_create('public', 'products', NULL, 'public', 'colors', 'id');
SELECT fkarray_create('public', 'products', 'color_ids', NULL, 'colors', 'id');
SELECT fkarray_create('public', 'products', 'color_ids', 'public', NULL, 'id');
SELECT fkarray_create('public', 'products', 'color_ids', 'public', 'colors', NULL);

-- Null parameters in fkarray_drop
SELECT fkarray_drop(NULL, 'products', 'color_ids', 'public', 'colors', 'id');
SELECT fkarray_drop('public', NULL, 'color_ids', 'public', 'colors', 'id');
SELECT fkarray_drop('public', 'products', NULL, 'public', 'colors', 'id');
SELECT fkarray_drop('public', 'products', 'color_ids', NULL, 'colors', 'id');
SELECT fkarray_drop('public', 'products', 'color_ids', 'public', NULL, 'id');
SELECT fkarray_drop('public', 'products', 'color_ids', 'public', 'colors', NULL);
