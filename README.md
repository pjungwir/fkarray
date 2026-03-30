# fkarray

A PostgreSQL extension to enforce referential integrity between arrays of foreign keys and their referenced columns.

Ordinary foreign keys work on scalar columns. If you have a column like `tag_ids integer[]` that stores an array of references to another table's primary key, PostgreSQL provides no built-in way to enforce that every element in the array actually exists in the referenced table. `fkarray` fills that gap.

For `integer` array columns, `fkarray` uses the [intarray](https://www.postgresql.org/docs/current/intarray.html) extension's operators for efficient checking and cascading. For `bigint` array columns, it uses [bigintarray](https://github.com/pjungwir/bigintarray). Other array element types (e.g. `text`) use standard PostgreSQL functionality.

## Example

```sql
CREATE EXTENSION fkarray;
CREATE EXTENSION intarray;  -- needed for integer[] columns

CREATE TABLE colors (
  id    integer PRIMARY KEY,
  name  text NOT NULL
);

CREATE TABLE products (
  id        serial PRIMARY KEY,
  name      text NOT NULL,
  color_ids integer[] NOT NULL DEFAULT '{}'
);

-- Create the FK array constraint
SELECT fkarray_create(
  'public', 'products', 'color_ids',
  'public', 'colors', 'id'
);

-- Now referential integrity is enforced:
INSERT INTO colors VALUES (1, 'red'), (2, 'blue');
INSERT INTO products (name, color_ids) VALUES ('shirt', '{1,2}');  -- OK
INSERT INTO products (name, color_ids) VALUES ('pants', '{1,99}'); -- ERROR

-- Drop the constraint when no longer needed:
SELECT fkarray_drop(
  'public', 'products', 'color_ids',
  'public', 'colors', 'id'
);
```

## Installation

### Building from source

```
make
sudo make install
```

To build against a specific PostgreSQL version, set `PGCLUSTER`:

```
PGCLUSTER=16 make
sudo PGCLUSTER=16 make install
```

### Dependencies

- For `integer[]` foreign key columns: install the `intarray` extension (`CREATE EXTENSION intarray;`)
- For `bigint[]` foreign key columns: install the `bigintarray` extension (`CREATE EXTENSION bigintarray;`)
- Other array types (e.g. `text[]`) require no additional extensions.

### Enabling

```sql
CREATE EXTENSION fkarray;
```

## Usage

### Creating a constraint

```sql
SELECT fkarray_create(
  fk_schema, fk_table, fk_column,
  pk_schema, pk_table, pk_column,
  on_delete,  -- optional: 'no_action' (default) or 'cascade'
  on_update   -- optional: 'no_action' (default) or 'cascade'
);
```

Parameters:
- `fk_schema`, `fk_table`, `fk_column` — the referencing table's schema, name, and array column
- `pk_schema`, `pk_table`, `pk_column` — the referenced table's schema, name, and unique/primary key column
- `on_delete` — what to do when a referenced row is deleted: `'no_action'` (error, default) or `'cascade'` (remove the value from all referencing arrays)
- `on_update` — what to do when a referenced key value is updated: `'no_action'` (error, default) or `'cascade'` (remove the old value from all referencing arrays)

Validations performed:
- Both tables and columns must exist
- The referencing column must be an array type
- The referenced column type must match the array's element type
- The referenced column must have a unique or primary key index

### Dropping a constraint

```sql
SELECT fkarray_drop(
  fk_schema, fk_table, fk_column,
  pk_schema, pk_table, pk_column,
  if_exists  -- optional: default false
);
```

Set `if_exists` to `true` to suppress errors if the triggers don't exist.

## Running tests

```
make installcheck
```

To test across multiple PostgreSQL versions (13–18):

```
./test-all-versions.sh
```

This script requires `sudo` for `make install` and expects all target versions to be installed with clusters discoverable via `pg_lsclusters`.

## TODO

- Cache plans like `ri_triggers.c`.
- For {big,}intarray, would `fkattr # $1 > 0` be faster than `$1 = ANY (fkattr)`, assuming a gist/gin index on the column?
- Use regclass instead of schema+tablename params. But we *must* include the schema in the generated SQL.
- Support multi-column references? What would that look like in the array?

## License

MIT
