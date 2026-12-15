CLASS ltcl_update_rows DEFINITION FINAL
  FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.
  PRIVATE SECTION.
    " 本地结构（无 DDIC）：与 INSERT 测试同形；UPDATE 的行转换与
    " INSERT 共享同一 build_rows 形态，这里只冒烟装配与收集
    DATA mo_struct TYPE REF TO cl_abap_structdescr.

    METHODS get_struct RETURNING VALUE(ro_struct) TYPE REF TO cl_abap_structdescr.
    METHODS rows_converted FOR TESTING.
    METHODS error_collected FOR TESTING.
ENDCLASS.

CLASS ltcl_update_rows IMPLEMENTATION.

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
    FIELD-SYMBOLS:                     <lt_tab> TYPE STANDARD TABLE.
    DATA lo_cut TYPE REF TO zcl_dyn_update.
    lo_cut = NEW #( ).
    DATA lt_rows TYPE zif_dyn_row_source=>tt_rows.
    APPEND VALUE #( pairs = VALUE #( ( name = 'F_CHAR' value = 'a' )
                                     ( name = 'F_INT'  value = '7' ) ) ) TO lt_rows.
    DATA lt_err TYPE zdyn_t_row_error.
    DATA lr_tab TYPE REF TO data.
    lo_cut->build_rows( EXPORTING iv_table      = '-'
                                  it_rows       = lt_rows
                                  io_struct     = get_struct( )
                        IMPORTING et_row_errors = lt_err
                                  er_table      = lr_tab ).
    cl_abap_unit_assert=>assert_initial( lt_err ).
    ASSIGN lr_tab->* TO <lt_tab>.
    cl_abap_unit_assert=>assert_equals( exp = 1 act = lines( <lt_tab> ) ).
  ENDMETHOD.

  METHOD error_collected.
    FIELD-SYMBOLS:                     <lt_tab> TYPE STANDARD TABLE.
    " 不存在的字段 -> 行错误 518，坏行不进表（D8 有错全不写）
    DATA lo_cut TYPE REF TO zcl_dyn_update.
    lo_cut = NEW #( ).
    DATA lt_rows TYPE zif_dyn_row_source=>tt_rows.
    APPEND VALUE #( pairs = VALUE #( ( name = 'NOPE' value = 'x' ) ) ) TO lt_rows.
    DATA lt_err TYPE zdyn_t_row_error.
    DATA lr_tab TYPE REF TO data.
    lo_cut->build_rows( EXPORTING iv_table      = 'ZTEST'
                                  it_rows       = lt_rows
                                  io_struct     = get_struct( )
                        IMPORTING et_row_errors = lt_err
                                  er_table      = lr_tab ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = lines( lt_err ) ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_field_unknown
                                        act = lt_err[ 1 ]-msg_no ).
    ASSIGN lr_tab->* TO <lt_tab>.
    cl_abap_unit_assert=>assert_initial( <lt_tab> ).
  ENDMETHOD.

ENDCLASS.
