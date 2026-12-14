CLASS ltcl_dyn_tab_query DEFINITION FINAL
  FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.
  PRIVATE SECTION.
    METHODS query_empty_table_name FOR TESTING.
ENDCLASS.

CLASS ltcl_dyn_tab_query IMPLEMENTATION.
  METHOD query_empty_table_name.
    DATA lo_cut TYPE REF TO zcl_dyn_tab_query.
    DATA lv_data TYPE string.
    DATA lt_fields TYPE zcl_dyn_tab_query=>tt_fields.
    lo_cut = NEW zcl_dyn_tab_query( ).
    lo_cut->query( EXPORTING query_table = space
                   IMPORTING ev_data   = lv_data
                             et_fields = lt_fields ).
    cl_abap_unit_assert=>assert_true( xsdbool( lv_data CS 'ERROR' ) ).
  ENDMETHOD.
ENDCLASS.
