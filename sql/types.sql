-- Test different column types

-- Test with text type
CREATE TABLE text_parents (
  code  text PRIMARY KEY
);

CREATE TABLE text_children (
  id      serial PRIMARY KEY,
  codes   text[] NOT NULL DEFAULT '{}'
);

SELECT fkarray_create('public', 'text_children', 'codes', 'public', 'text_parents', 'code');

INSERT INTO text_parents VALUES ('A'), ('B'), ('C');
INSERT INTO text_children (codes) VALUES ('{A,B}');
INSERT INTO text_children (codes) VALUES ('{A,Z}');  -- should fail

SELECT fkarray_drop('public', 'text_children', 'codes', 'public', 'text_parents', 'code');

-- Test cascade with text type
CREATE TABLE text_children2 (
  id      serial PRIMARY KEY,
  codes   text[] NOT NULL DEFAULT '{}'
);

SELECT fkarray_create('public', 'text_children2', 'codes', 'public', 'text_parents', 'code',
                       '{"on_delete": "cascade"}');

INSERT INTO text_children2 (codes) VALUES ('{A,B}');
DELETE FROM text_parents WHERE code = 'B';
SELECT codes FROM text_children2;

SELECT fkarray_drop('public', 'text_children2', 'codes', 'public', 'text_parents', 'code');

-- Test with bigint (requires bigintarray, which conflicts with intarray)
-- This just verifies the error message is helpful when bigintarray is not installed
CREATE TABLE big_parents (
  id    bigint PRIMARY KEY
);

CREATE TABLE big_children (
  id      serial PRIMARY KEY,
  parent_ids bigint[] NOT NULL DEFAULT '{}'
);

SELECT fkarray_create('public', 'big_children', 'parent_ids', 'public', 'big_parents', 'id');
