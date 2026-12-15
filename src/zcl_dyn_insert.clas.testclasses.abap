CLASS ltcl_insert_rows DEFINITION FINAL
  FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.
  PRIVATE SECTION.
    " 本地结构（无 DDIC）：MANDT + 字符 + 整型
    DATA mo_struct TYPE REF TO cl_abap_structdescr.

    METHODS get_struct RETURNING VALUE(ro_struct) TYPE REF TO cl_abap_structdescr.
    METHODS rows_converted FOR TESTING.
    METHODS missing_field_collected FOR TESTING.
    METHODS conversion_fail_collected FOR TESTING.
    METHODS mandt_filled FOR TESTING.
ENDCLASS.

CLASS ltcl_insert_rows IMPLEMENTATION.

  METHOD get_struct.
    IF mo_struct IS INITIAL.
      mo_struct = cl_abap_structdescr=>create(
        VALUE #( ( name = 'MANDT'  type = cl_abap_elemdescr=>get_c( 3 ) )
                 ( name = 'F_CHAR' type = cl_abap_elemdescr=>get_c( 10 ) )
                 ( name = 'F_INT'  type = cl_abap_elemdescr=>get_i( ) ) ) ).
    ENDIF.
    ro_struct = mo_struct.
  ENDMETHOD.

  METHOD rows_converted.
    FIELD-SYMBOLS:                     <lt_tab> TYPE STANDARD TABLE,
                    <ls_row> TYPE any,
                    <lv> TYPE any.
    " 两个行的字符串值按赋值转换落入字段
    DATA lo_cut TYPE REF TO zcl_dyn_insert.
    lo_cut = NEW #( ).
    DATA lt_rows TYPE zif_dyn_row_source=>tt_rows.
    APPEND VALUE #( pairs = VALUE #( ( name = 'F_CHAR' value = 'a' )
                                     ( name = 'F_INT'  value = '7' ) ) ) TO lt_rows.
    APPEND VALUE #( pairs = VALUE #( ( name = 'F_INT' value = '8' ) ) ) TO lt_rows.
    DATA lt_err TYPE zdyn_t_row_error.
    DATA lr_tab TYPE REF TO data.
    lo_cut->build_rows( EXPORTING iv_table      = '-'
                                  it_rows       = lt_rows
                                  io_struct     = get_struct( )
                        IMPORTING et_row_errors = lt_err
                                  er_table      = lr_tab ).
    cl_abap_unit_assert=>assert_initial( lt_err ).
    ASSIGN lr_tab->* TO <lt_tab>.
    cl_abap_unit_assert=>assert_equals( exp = 2 act = lines( <lt_tab> ) ).
    READ TABLE <lt_tab> INDEX 2 ASSIGNING <ls_row>.
    ASSIGN COMPONENT 'F_INT' OF STRUCTURE <ls_row> TO <lv>.
    cl_abap_unit_assert=>assert_equals( exp = 8 act = <lv> ).
  ENDMETHOD.

  METHOD missing_field_collected.
    FIELD-SYMBOLS:                     <ls_err> TYPE zdyn_s_row_error,
                    <lt_tab> TYPE STANDARD TABLE.
    " 行 2 里有不存在的字段：行错误 518 全量收集，坏行不进表（D8）
    DATA lo_cut TYPE REF TO zcl_dyn_insert.
    lo_cut = NEW #( ).
    DATA lt_rows TYPE zif_dyn_row_source=>tt_rows.
    APPEND VALUE #( pairs = VALUE #( ( name = 'F_CHAR' value = 'a' ) ) ) TO lt_rows.
    APPEND VALUE #( pairs = VALUE #( ( name = 'NOPE' value = 'x' ) ) ) TO lt_rows.
    DATA lt_err TYPE zdyn_t_row_error.
    DATA lr_tab TYPE REF TO data.
    lo_cut->build_rows( EXPORTING iv_table      = 'ZTEST'
                                  it_rows       = lt_rows
                                  io_struct     = get_struct( )
                        IMPORTING et_row_errors = lt_err
                                  er_table      = lr_tab ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = lines( lt_err ) ).
    ASSIGN lt_err[ 1 ] TO <ls_err>.
    cl_abap_unit_assert=>assert_equals( exp = 2 act = <ls_err>-row ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_field_unknown act = <ls_err>-msg_no ).
    ASSIGN lr_tab->* TO <lt_tab>.
    cl_abap_unit_assert=>assert_equals( exp = 1 act = lines( <lt_tab> ) ).
  ENDMETHOD.

  METHOD conversion_fail_collected.
    " 整数字段收字母：行错误 519
    DATA lo_cut TYPE REF TO zcl_dyn_insert.
    lo_cut = NEW #( ).
    DATA lt_rows TYPE zif_dyn_row_source=>tt_rows.
    APPEND VALUE #( pairs = VALUE #( ( name = 'F_INT' value = 'abc' ) ) ) TO lt_rows.
    DATA lt_err TYPE zdyn_t_row_error.
    DATA lr_tab TYPE REF TO data.
    lo_cut->build_rows( EXPORTING iv_table      = 'ZTEST'
                                  it_rows       = lt_rows
                                  io_struct     = get_struct( )
                        IMPORTING et_row_errors = lt_err
                                  er_table      = lr_tab ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = lines( lt_err ) ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_value_rejected
                                        act = lt_err[ 1 ]-msg_no ).
  ENDMETHOD.

  METHOD mandt_filled.
    FIELD-SYMBOLS:                     <lt_tab> TYPE STANDARD TABLE,
                    <ls_row> TYPE any,
                    <lv> TYPE any.
    " 行内未给 MANDT：兜底 sy-mandt（显式异 client 由编排器 536 拒绝）
    DATA lo_cut TYPE REF TO zcl_dyn_insert.
    lo_cut = NEW #( ).
    DATA lt_rows TYPE zif_dyn_row_source=>tt_rows.
    APPEND VALUE #( pairs = VALUE #( ( name = 'F_CHAR' value = 'a' ) ) ) TO lt_rows.
    DATA lt_err TYPE zdyn_t_row_error.
    DATA lr_tab TYPE REF TO data.
    lo_cut->build_rows( EXPORTING iv_table      = 'ZTEST'
                                  it_rows       = lt_rows
                                  io_struct     = get_struct( )
                        IMPORTING et_row_errors = lt_err
                                  er_table      = lr_tab ).
    cl_abap_unit_assert=>assert_initial( lt_err ).
    ASSIGN lr_tab->* TO <lt_tab>.
    READ TABLE <lt_tab> INDEX 1 ASSIGNING <ls_row>.
    ASSIGN COMPONENT 'MANDT' OF STRUCTURE <ls_row> TO <lv>.
    cl_abap_unit_assert=>assert_equals( exp = sy-mandt act = <lv> ).
  ENDMETHOD.

ENDCLASS.
