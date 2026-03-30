-- fkarray: Enforce referential integrity between arrays of foreign keys
-- and their references.

-- C trigger functions
CREATE FUNCTION fkarray_check_referencing_change()
RETURNS trigger
AS 'MODULE_PATHNAME'
LANGUAGE C;

CREATE FUNCTION fkarray_check_referenced_change()
RETURNS trigger
AS 'MODULE_PATHNAME'
LANGUAGE C;

-- fkarray_create: Set up FK array constraint between two tables.
--
-- Parameters:
--   p_fk_schema  - schema of the referencing table
--   p_fk_table   - referencing table name
--   p_fk_col     - referencing column (must be an array)
--   p_pk_schema  - schema of the referenced table
--   p_pk_table   - referenced table name
--   p_pk_col     - referenced column (must be unique, same base type as array)
--   p_options    - jsonb with optional keys:
--                    on_delete: 'no_action' (default) or 'cascade'
--                    on_update: 'no_action' (default) or 'cascade'
CREATE FUNCTION fkarray_create(
  p_fk_schema  text,
  p_fk_table   text,
  p_fk_col     text,
  p_pk_schema  text,
  p_pk_table   text,
  p_pk_col     text,
  p_options    jsonb DEFAULT '{}'
)
RETURNS void
LANGUAGE plpgsql
AS $func$
DECLARE
  v_fk_qual      text;
  v_pk_qual      text;
  v_fk_type      text;
  v_fk_elemtype  text;
  v_pk_type      text;
  v_has_unique   boolean;
  v_trig_prefix  text;
  p_on_delete    text;
  p_on_update    text;
  v_key          text;
BEGIN
  -- Validate required parameters are not null
  IF p_fk_schema IS NULL THEN RAISE EXCEPTION 'p_fk_schema must not be null'; END IF;
  IF p_fk_table  IS NULL THEN RAISE EXCEPTION 'p_fk_table must not be null';  END IF;
  IF p_fk_col    IS NULL THEN RAISE EXCEPTION 'p_fk_col must not be null';    END IF;
  IF p_pk_schema IS NULL THEN RAISE EXCEPTION 'p_pk_schema must not be null'; END IF;
  IF p_pk_table  IS NULL THEN RAISE EXCEPTION 'p_pk_table must not be null';  END IF;
  IF p_pk_col    IS NULL THEN RAISE EXCEPTION 'p_pk_col must not be null';    END IF;

  -- Extract options
  p_on_delete := coalesce(p_options->>'on_delete', 'no_action');
  p_on_update := coalesce(p_options->>'on_update', 'no_action');

  -- Check for unknown option keys
  FOR v_key IN SELECT jsonb_object_keys(p_options)
  LOOP
    IF v_key NOT IN ('on_delete', 'on_update') THEN
      RAISE EXCEPTION 'unknown option "%"', v_key;
    END IF;
  END LOOP;

  -- Validate on_delete/on_update values
  IF p_on_delete NOT IN ('no_action', 'cascade') THEN
    RAISE EXCEPTION 'on_delete must be "no_action" or "cascade", got "%"', p_on_delete;
  END IF;
  IF p_on_update NOT IN ('no_action', 'cascade') THEN
    RAISE EXCEPTION 'on_update must be "no_action" or "cascade", got "%"', p_on_update;
  END IF;

  -- Build schema-qualified names
  v_fk_qual := quote_ident(p_fk_schema) || '.' || quote_ident(p_fk_table);
  v_pk_qual := quote_ident(p_pk_schema) || '.' || quote_ident(p_pk_table);

  -- Check that the referencing table and column exist and get its type
  SELECT format_type(a.atttypid, a.atttypmod)
  INTO v_fk_type
  FROM pg_attribute a
  JOIN pg_class c ON c.oid = a.attrelid
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = p_fk_schema
    AND c.relname = p_fk_table
    AND a.attname = p_fk_col
    AND NOT a.attisdropped;

  IF v_fk_type IS NULL THEN
    RAISE EXCEPTION 'column "%.%.%" does not exist', p_fk_schema, p_fk_table, p_fk_col;
  END IF;

  -- Check that the referencing column is an array type
  IF v_fk_type !~ '\[\]$' THEN
    RAISE EXCEPTION 'column "%.%.%" is not an array type (got %)',
      p_fk_schema, p_fk_table, p_fk_col, v_fk_type;
  END IF;

  -- Get the element type of the array
  SELECT format_type(e.oid, NULL)
  INTO v_fk_elemtype
  FROM pg_attribute a
  JOIN pg_class c ON c.oid = a.attrelid
  JOIN pg_namespace n ON n.oid = c.relnamespace
  JOIN pg_type t ON t.oid = a.atttypid
  JOIN pg_type e ON e.oid = t.typelem
  WHERE n.nspname = p_fk_schema
    AND c.relname = p_fk_table
    AND a.attname = p_fk_col
    AND NOT a.attisdropped;

  -- Check that the referenced table and column exist and get its type
  SELECT format_type(a.atttypid, a.atttypmod)
  INTO v_pk_type
  FROM pg_attribute a
  JOIN pg_class c ON c.oid = a.attrelid
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = p_pk_schema
    AND c.relname = p_pk_table
    AND a.attname = p_pk_col
    AND NOT a.attisdropped;

  IF v_pk_type IS NULL THEN
    RAISE EXCEPTION 'column "%.%.%" does not exist', p_pk_schema, p_pk_table, p_pk_col;
  END IF;

  -- Check type compatibility: the referenced column type must match the array element type
  IF v_fk_elemtype <> v_pk_type THEN
    RAISE EXCEPTION 'type mismatch: referencing array element type is %, but referenced column type is %',
      v_fk_elemtype, v_pk_type;
  END IF;

  -- Check that required extensions are installed for integer/bigint types
  IF v_fk_elemtype = 'integer' THEN
    IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'intarray') THEN
      RAISE EXCEPTION 'intarray extension is not installed'
        USING HINT = 'Run CREATE EXTENSION intarray;';
    END IF;
  ELSIF v_fk_elemtype = 'bigint' THEN
    IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'bigintarray') THEN
      RAISE EXCEPTION 'bigintarray extension is not installed'
        USING HINT = 'Run CREATE EXTENSION bigintarray;';
    END IF;
  END IF;

  -- Check that the referenced column has a unique index
  SELECT EXISTS (
    SELECT 1
    FROM pg_index i
    JOIN pg_class ic ON ic.oid = i.indexrelid
    JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = i.indkey[0]
    JOIN pg_class c ON c.oid = i.indrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = p_pk_schema
      AND c.relname = p_pk_table
      AND a.attname = p_pk_col
      AND (i.indisunique OR i.indisprimary)
      AND i.indpred IS NULL         -- no partial index
  ) INTO v_has_unique;

  IF NOT v_has_unique THEN
    RAISE EXCEPTION 'column "%.%.%" does not have a unique index',
      p_pk_schema, p_pk_table, p_pk_col;
  END IF;

  -- Build a trigger name prefix
  v_trig_prefix := 'fkarray_' || p_fk_table || '_' || p_fk_col || '_' || p_pk_table || '_' || p_pk_col;

  -- Create trigger on the referencing table (AFTER INSERT OR UPDATE)
  EXECUTE format(
    'CREATE CONSTRAINT TRIGGER %I
     AFTER INSERT OR UPDATE OF %I ON %s
     FOR EACH ROW
     EXECUTE FUNCTION fkarray_check_referencing_change(%L, %L, %L, %L, %L, %L, %L)',
    v_trig_prefix || '_referencing',
    p_fk_col,
    v_fk_qual,
    v_pk_qual,       -- TGARG_PK_TABLE
    p_fk_col,        -- TGARG_FK_COL
    p_pk_col,        -- TGARG_PK_COL
    p_on_delete,     -- TGARG_ON_DELETE
    p_on_update,     -- TGARG_ON_UPDATE
    v_fk_qual,       -- TGARG_FK_TABLE
    v_fk_elemtype    -- TGARG_ELEM_TYPE
  );

  -- Create trigger on the referenced table (AFTER DELETE OR UPDATE)
  EXECUTE format(
    'CREATE CONSTRAINT TRIGGER %I
     AFTER DELETE OR UPDATE OF %I ON %s
     FOR EACH ROW
     EXECUTE FUNCTION fkarray_check_referenced_change(%L, %L, %L, %L, %L, %L, %L)',
    v_trig_prefix || '_referenced',
    p_pk_col,
    v_pk_qual,
    v_pk_qual,       -- TGARG_PK_TABLE
    p_fk_col,        -- TGARG_FK_COL
    p_pk_col,        -- TGARG_PK_COL
    p_on_delete,     -- TGARG_ON_DELETE
    p_on_update,     -- TGARG_ON_UPDATE
    v_fk_qual,       -- TGARG_FK_TABLE
    v_fk_elemtype    -- TGARG_ELEM_TYPE
  );
END;
$func$;

-- fkarray_drop: Remove FK array constraint triggers.
--
-- Parameters:
--   p_fk_schema  - schema of the referencing table
--   p_fk_table   - referencing table name
--   p_fk_col     - referencing column
--   p_pk_schema  - schema of the referenced table
--   p_pk_table   - referenced table name
--   p_pk_col     - referenced column
--   p_if_exists  - if true, don't error when triggers not found (default false)
CREATE FUNCTION fkarray_drop(
  p_fk_schema  text,
  p_fk_table   text,
  p_fk_col     text,
  p_pk_schema  text,
  p_pk_table   text,
  p_pk_col     text,
  p_if_exists  boolean DEFAULT false
)
RETURNS void
LANGUAGE plpgsql
AS $func$
DECLARE
  v_fk_qual      text;
  v_pk_qual      text;
  v_trig_prefix  text;
  v_if_exists    text := '';
BEGIN
  -- Validate required parameters are not null
  IF p_fk_schema IS NULL THEN RAISE EXCEPTION 'p_fk_schema must not be null'; END IF;
  IF p_fk_table  IS NULL THEN RAISE EXCEPTION 'p_fk_table must not be null';  END IF;
  IF p_fk_col    IS NULL THEN RAISE EXCEPTION 'p_fk_col must not be null';    END IF;
  IF p_pk_schema IS NULL THEN RAISE EXCEPTION 'p_pk_schema must not be null'; END IF;
  IF p_pk_table  IS NULL THEN RAISE EXCEPTION 'p_pk_table must not be null';  END IF;
  IF p_pk_col    IS NULL THEN RAISE EXCEPTION 'p_pk_col must not be null';    END IF;

  v_fk_qual := quote_ident(p_fk_schema) || '.' || quote_ident(p_fk_table);
  v_pk_qual := quote_ident(p_pk_schema) || '.' || quote_ident(p_pk_table);
  v_trig_prefix := 'fkarray_' || p_fk_table || '_' || p_fk_col || '_' || p_pk_table || '_' || p_pk_col;

  IF p_if_exists THEN
    v_if_exists := 'IF EXISTS ';
  END IF;

  EXECUTE format(
    'DROP TRIGGER %s%I ON %s',
    v_if_exists,
    v_trig_prefix || '_referencing',
    v_fk_qual
  );

  EXECUTE format(
    'DROP TRIGGER %s%I ON %s',
    v_if_exists,
    v_trig_prefix || '_referenced',
    v_pk_qual
  );
END;
$func$;
