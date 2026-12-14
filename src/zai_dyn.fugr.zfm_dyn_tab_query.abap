FUNCTION zfm_dyn_tab_query.
*"----------------------------------------------------------------------
*"*"Local Interface:
*"  IMPORTING
*"     VALUE(QUERY_TABLE) TYPE  DD02L-TABNAME
*"     VALUE(NO_DATA) TYPE  SONV-FLAG DEFAULT SPACE
*"     VALUE(ROWSKIPS) TYPE  I DEFAULT 0
*"     VALUE(ROWCOUNT) TYPE  I DEFAULT 0
*"  EXPORTING
*"     VALUE(DATA) TYPE  STRING
*"  TABLES
*"      OPTIONS STRUCTURE  /SAPDS/RFC_DB_OPT
*"      FIELDS STRUCTURE  ZDYN_RFC_DB_FLD
*"----------------------------------------------------------------------
  DATA lt_options    TYPE zcl_dyn_tab_query=>tt_options.
  DATA lt_fields_in  TYPE zcl_dyn_tab_query=>tt_fields.
  DATA lt_fields_out TYPE zcl_dyn_tab_query=>tt_fields.

  lt_options   = options[].
  lt_fields_in = fields[].

  zcl_dyn_tab_query=>query(
    EXPORTING
      query_table = query_table
      no_data     = no_data
      rowskips    = rowskips
      rowcount    = rowcount
      it_options  = lt_options
      it_fields   = lt_fields_in
    IMPORTING
      ev_data     = data
      et_fields   = lt_fields_out ).

  fields[] = lt_fields_out.

ENDFUNCTION.
