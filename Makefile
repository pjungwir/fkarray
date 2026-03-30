MODULES = fkarray
EXTENSION = fkarray
EXTENSION_VERSION = 1.0.0
DATA = $(EXTENSION)--$(EXTENSION_VERSION).sql
PGFILEDESC = "fkarray - arrays of foreign keys"

REGRESS = create_fkarray \
          insert_referencing \
          update_referencing \
          delete_referenced \
          update_referenced \
          cascade_delete \
          cascade_update \
          drop_fkarray \
          types \
          errors


PG_CPPFLAGS += -Werror

PG_CONFIG ?= pg_config

PGXS := $(shell $(PG_CONFIG) --pgxs)
include $(PGXS)
REGRESS_OPTS = --dbname=$(EXTENSION)_regression # This must come *after* the include since we override the built-in --dbname.

release:
	git tag v$(EXTENSION_VERSION)
	git archive --format zip --prefix=$(EXTENSION)-$(EXTENSION_VERSION)/ --output $(EXTENSION)-$(EXTENSION_VERSION).zip master

.PHONY: release
