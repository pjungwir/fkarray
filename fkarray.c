/*-------------------------------------------------------------------------
 *
 * fkarray.c
 *
 *    Trigger functions to enforce referential integrity between
 *    arrays of foreign keys and their referenced columns.
 *
 * Copyright (c) 2026, Paul A. Jungwirth
 *
 *-------------------------------------------------------------------------
 */

#include "postgres.h"

#include "access/htup_details.h"
#include "catalog/pg_type.h"
#include "commands/trigger.h"
#include "executor/spi.h"
#include "lib/stringinfo.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/datum.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"

PG_MODULE_MAGIC;

PG_FUNCTION_INFO_V1(fkarray_check_referencing_change);
PG_FUNCTION_INFO_V1(fkarray_check_referenced_change);

/*
 * Parse trigger arguments. We expect:
 *   tgargs[0] = referenced schema-qualified table name
 *   tgargs[1] = referencing (FK array) column name
 *   tgargs[2] = referenced (PK) column name
 *   tgargs[3] = on_delete action ("no_action" or "cascade")
 *   tgargs[4] = on_update action ("no_action" or "cascade")
 *   tgargs[5] = referencing schema-qualified table name (for error messages on the referenced side)
 *   tgargs[6] = element type name ("integer", "bigint", or other)
 */
#define TGARG_PK_TABLE     0
#define TGARG_FK_COL       1
#define TGARG_PK_COL       2
#define TGARG_ON_DELETE     3
#define TGARG_ON_UPDATE     4
#define TGARG_FK_TABLE      5
#define TGARG_ELEM_TYPE     6
#define TGARG_COUNT         7

/*
 * Check that the required extension (intarray or bigintarray) is installed
 * for integer/bigint element types.
 */
static void
check_extension_available(const char *elem_type)
{
	int			ret;
	bool		found = false;

	if (strcmp(elem_type, "integer") == 0)
	{
		ret = SPI_execute("SELECT 1 FROM pg_extension WHERE extname = 'intarray'", true, 1);
		if (ret != SPI_OK_SELECT)
			elog(ERROR, "SPI_execute failed: %s", SPI_result_code_string(ret));
		found = (SPI_processed > 0);
		if (!found)
			ereport(ERROR,
					(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
					 errmsg("intarray extension is not installed"),
					 errhint("Run CREATE EXTENSION intarray;")));
	}
	else if (strcmp(elem_type, "bigint") == 0)
	{
		ret = SPI_execute("SELECT 1 FROM pg_extension WHERE extname = 'bigintarray'", true, 1);
		if (ret != SPI_OK_SELECT)
			elog(ERROR, "SPI_execute failed: %s", SPI_result_code_string(ret));
		found = (SPI_processed > 0);
		if (!found)
			ereport(ERROR,
					(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
					 errmsg("bigintarray extension is not installed"),
					 errhint("Run CREATE EXTENSION bigintarray;")));
	}
	/* For other types, no special extension is needed */
}

/*
 * fkarray_check_referencing_change
 *
 * Called AFTER INSERT or UPDATE on the referencing (FK array) table.
 * Checks that every element in the FK array column exists in the
 * referenced (PK) table.
 */
Datum
fkarray_check_referencing_change(PG_FUNCTION_ARGS)
{
	TriggerData	   *trigdata = (TriggerData *) fcinfo->context;
	Trigger		   *trigger;
	TupleDesc		tupdesc;
	HeapTuple		newtuple;
	const char	   *pk_table;
	const char	   *fk_col;
	const char	   *pk_col;
	const char	   *elem_type;
	int				fk_attnum;
	bool			isnull;
	Datum			arr_datum;
	StringInfoData	querybuf;
	int				ret;

	/* Validate trigger context */
	if (!CALLED_AS_TRIGGER(fcinfo))
		elog(ERROR, "fkarray_check_referencing_change: not called by trigger manager");

	if (!TRIGGER_FIRED_AFTER(trigdata->tg_event) ||
		!TRIGGER_FIRED_FOR_ROW(trigdata->tg_event))
		elog(ERROR, "fkarray_check_referencing_change: must be fired AFTER ROW");

	trigger = trigdata->tg_trigger;
	if (trigger->tgnargs < TGARG_COUNT)
		elog(ERROR, "fkarray_check_referencing_change: expected %d arguments, got %d",
			 TGARG_COUNT, trigger->tgnargs);

	pk_table  = trigger->tgargs[TGARG_PK_TABLE];
	fk_col    = trigger->tgargs[TGARG_FK_COL];
	pk_col    = trigger->tgargs[TGARG_PK_COL];
	elem_type = trigger->tgargs[TGARG_ELEM_TYPE];

	if (!TRIGGER_FIRED_BY_INSERT(trigdata->tg_event) &&
		!TRIGGER_FIRED_BY_UPDATE(trigdata->tg_event))
		return PointerGetDatum(NULL);

	/* Get the NEW tuple */
	if (TRIGGER_FIRED_BY_UPDATE(trigdata->tg_event))
		newtuple = trigdata->tg_newtuple;
	else
		newtuple = trigdata->tg_trigtuple;

	tupdesc = trigdata->tg_relation->rd_att;
	fk_attnum = SPI_fnumber(tupdesc, fk_col);
	if (fk_attnum == SPI_ERROR_NOATTRIBUTE)
		elog(ERROR, "fkarray_check_referencing_change: column \"%s\" not found", fk_col);

	arr_datum = SPI_getbinval(newtuple, tupdesc, fk_attnum, &isnull);
	if (isnull)
		return PointerGetDatum(NULL);  /* NULL array = no constraint to check */

	/* Check for empty array */
	{
		ArrayType  *arr = DatumGetArrayTypeP(arr_datum);

		if (ARR_NDIM(arr) == 0 || ArrayGetNItems(ARR_NDIM(arr), ARR_DIMS(arr)) == 0)
			return PointerGetDatum(NULL);  /* Empty array, nothing to check */
	}

	SPI_connect();

	check_extension_available(elem_type);

	/*
	 * Build a query to find any array element NOT present in the referenced table.
	 * We use unnest() which works for all array types.
	 */
	initStringInfo(&querybuf);
	appendStringInfo(&querybuf,
		"SELECT elem.v FROM unnest($1::%s[]) AS elem(v) "
		"WHERE NOT EXISTS ("
		"SELECT 1 FROM %s WHERE %s = elem.v"
		") LIMIT 1",
		elem_type, pk_table, pk_col);

	{
		Oid			argtypes[1];
		Datum		values[1];
		char		nulls[1] = {' '};
		Oid			arr_typoid;

		arr_typoid = SPI_gettypeid(tupdesc, fk_attnum);
		argtypes[0] = arr_typoid;
		values[0] = arr_datum;

		ret = SPI_execute_with_args(querybuf.data, 1, argtypes, values, nulls, true, 1);
		if (ret != SPI_OK_SELECT)
			elog(ERROR, "SPI_execute_with_args failed: %s", SPI_result_code_string(ret));

		if (SPI_processed > 0)
		{
			/* There is at least one missing value */
			char	   *val;

			val = SPI_getvalue(SPI_tuptable->vals[0],
							   SPI_tuptable->tupdesc, 1);

			SPI_finish();

			ereport(ERROR,
					(errcode(ERRCODE_FOREIGN_KEY_VIOLATION),
					 errmsg("insert or update on table \"%s\" violates foreign key array constraint",
							RelationGetRelationName(trigdata->tg_relation)),
					 errdetail("Key (%s)={%s} is not present in table \"%s\".",
							   fk_col, val ? val : "NULL", pk_table)));
		}
	}

	SPI_finish();

	return PointerGetDatum(NULL);
}

/*
 * fkarray_check_referenced_change
 *
 * Called AFTER DELETE or UPDATE on the referenced (PK) table.
 * Ensures no dangling references exist in the FK array column.
 * Depending on on_delete/on_update, raises an error or cascades.
 */
Datum
fkarray_check_referenced_change(PG_FUNCTION_ARGS)
{
	TriggerData	   *trigdata = (TriggerData *) fcinfo->context;
	Trigger		   *trigger;
	TupleDesc		tupdesc;
	HeapTuple		oldtuple;
	const char	   *fk_table;
	const char	   *fk_col;
	const char	   *pk_col;
	const char	   *on_delete;
	const char	   *on_update;
	const char	   *elem_type;
	const char	   *action;
	int				pk_attnum;
	bool			isnull;
	Datum			pk_val;
	char		   *pk_val_str;
	StringInfoData	querybuf;
	int				ret;
	bool			is_cascade;

	/* Validate trigger context */
	if (!CALLED_AS_TRIGGER(fcinfo))
		elog(ERROR, "fkarray_check_referenced_change: not called by trigger manager");

	if (!TRIGGER_FIRED_AFTER(trigdata->tg_event) ||
		!TRIGGER_FIRED_FOR_ROW(trigdata->tg_event))
		elog(ERROR, "fkarray_check_referenced_change: must be fired AFTER ROW");

	trigger = trigdata->tg_trigger;
	if (trigger->tgnargs < TGARG_COUNT)
		elog(ERROR, "fkarray_check_referenced_change: expected %d arguments, got %d",
			 TGARG_COUNT, trigger->tgnargs);
	fk_col    = trigger->tgargs[TGARG_FK_COL];
	pk_col    = trigger->tgargs[TGARG_PK_COL];
	on_delete = trigger->tgargs[TGARG_ON_DELETE];
	on_update = trigger->tgargs[TGARG_ON_UPDATE];
	fk_table  = trigger->tgargs[TGARG_FK_TABLE];
	elem_type = trigger->tgargs[TGARG_ELEM_TYPE];

	/* Determine which action applies */
	if (!TRIGGER_FIRED_BY_DELETE(trigdata->tg_event) &&
		!TRIGGER_FIRED_BY_UPDATE(trigdata->tg_event))
		return PointerGetDatum(NULL);

	if (TRIGGER_FIRED_BY_DELETE(trigdata->tg_event))
		action = on_delete;
	else
		action = on_update;

	is_cascade = (strcmp(action, "cascade") == 0);

	/* Get the OLD tuple to find the old PK value */
	oldtuple = trigdata->tg_trigtuple;
	tupdesc = trigdata->tg_relation->rd_att;

	pk_attnum = SPI_fnumber(tupdesc, pk_col);
	if (pk_attnum == SPI_ERROR_NOATTRIBUTE)
		elog(ERROR, "fkarray_check_referenced_change: column \"%s\" not found", pk_col);

	pk_val = SPI_getbinval(oldtuple, tupdesc, pk_attnum, &isnull);
	if (isnull)
		return PointerGetDatum(NULL);  /* NULL PK value, nothing to check */

	/*
	 * For UPDATE, if the PK value hasn't changed, there's nothing to do.
	 */
	if (TRIGGER_FIRED_BY_UPDATE(trigdata->tg_event))
	{
		HeapTuple	newtuple = trigdata->tg_newtuple;
		bool		newisnull;
		Datum		new_pk_val;
		Oid			pk_typoid;
		bool		typbyval;
		int16		typlen;

		new_pk_val = SPI_getbinval(newtuple, tupdesc, pk_attnum, &newisnull);
		if (newisnull && isnull)
			return PointerGetDatum(NULL);

		pk_typoid = SPI_gettypeid(tupdesc, pk_attnum);
		get_typlenbyval(pk_typoid, &typlen, &typbyval);

		if (!newisnull && !isnull &&
			datumIsEqual(pk_val, new_pk_val, typbyval, typlen))
			return PointerGetDatum(NULL);
	}

	pk_val_str = SPI_getvalue(oldtuple, tupdesc, pk_attnum);

	SPI_connect();

	check_extension_available(elem_type);

	if (is_cascade)
	{
		/*
		 * CASCADE: remove the old PK value from all FK arrays that reference it.
		 * For integer/bigint we can use intarray/bigintarray's - operator.
		 * For other types we use array_remove().
		 */
		initStringInfo(&querybuf);

		if (strcmp(elem_type, "integer") == 0)
		{
			appendStringInfo(&querybuf,
				"UPDATE %s SET %s = %s - $1::integer "
				"WHERE $1::integer = ANY(%s)",
				fk_table, fk_col, fk_col, fk_col);
		}
		else if (strcmp(elem_type, "bigint") == 0)
		{
			appendStringInfo(&querybuf,
				"UPDATE %s SET %s = %s - $1::bigint "
				"WHERE $1::bigint = ANY(%s)",
				fk_table, fk_col, fk_col, fk_col);
		}
		else
		{
			appendStringInfo(&querybuf,
				"UPDATE %s SET %s = array_remove(%s, $1::%s) "
				"WHERE $1::%s = ANY(%s)",
				fk_table, fk_col, fk_col, elem_type,
				elem_type, fk_col);
		}

		{
			Oid			argtypes[1];
			Datum		values[1];
			char		nulls[1] = {' '};
			Oid			pk_typoid;

			pk_typoid = SPI_gettypeid(tupdesc, pk_attnum);
			argtypes[0] = pk_typoid;
			values[0] = pk_val;

			ret = SPI_execute_with_args(querybuf.data, 1, argtypes, values, nulls, false, 0);
			if (ret != SPI_OK_UPDATE)
				elog(ERROR, "SPI_execute_with_args failed: %s", SPI_result_code_string(ret));
		}
	}
	else
	{
		/*
		 * NO ACTION: check if any FK array still references the old PK value.
		 */
		initStringInfo(&querybuf);
		appendStringInfo(&querybuf,
			"SELECT 1 FROM %s WHERE $1::%s = ANY(%s) LIMIT 1",
			fk_table, elem_type, fk_col);

		{
			Oid			argtypes[1];
			Datum		values[1];
			char		nulls[1] = {' '};
			Oid			pk_typoid;

			pk_typoid = SPI_gettypeid(tupdesc, pk_attnum);
			argtypes[0] = pk_typoid;
			values[0] = pk_val;

			ret = SPI_execute_with_args(querybuf.data, 1, argtypes, values, nulls, true, 1);
			if (ret != SPI_OK_SELECT)
				elog(ERROR, "SPI_execute_with_args failed: %s", SPI_result_code_string(ret));

			if (SPI_processed > 0)
			{
				SPI_finish();

				ereport(ERROR,
						(errcode(ERRCODE_FOREIGN_KEY_VIOLATION),
						 errmsg("update or delete on table \"%s\" violates foreign key array constraint on table \"%s\"",
								RelationGetRelationName(trigdata->tg_relation),
								fk_table),
						 errdetail("Key (%s)=(%s) is still referenced from table \"%s\".",
								   pk_col, pk_val_str ? pk_val_str : "NULL", fk_table)));
			}
		}
	}

	SPI_finish();

	return PointerGetDatum(NULL);
}
