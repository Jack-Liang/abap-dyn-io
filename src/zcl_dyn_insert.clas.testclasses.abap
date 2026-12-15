CLASS ltcl_insert_rows DEFINITION FINAL
  FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.
  PRIVATE SECTION.
    " 行转换矩阵已共享到 ZCL_DYN_ROW_BINDER 的测试类（评审 2026-12-15
    " P2）；这里只冒烟 execute 的收集短路路径（有错全不写，SQL 不执行）。
    " SQL 落库行为由系统冒烟覆盖（开发约定）
    DATA mo_struct TYPE REF TO cl_abap_structdescr.

    METHODS get_struct RETURNING VALUE(ro_struct) TYPE REF TO cl_abap_structdescr.
    METHODS errors_block_sql FOR TESTING.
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

  METHOD errors_block_sql.
    " 不存在字段 -> 行错误 518 全量收集，execute 在 SQL 之前短路（D8）
    DATA lo_cut TYPE REF TO zcl_dyn_insert.
    lo_cut = NEW #( ).
    DATA lt_rows TYPE zif_dyn_row_source=>tt_rows.
    APPEND VALUE #( pairs = VALUE #( ( name = 'NOPE' value = 'x' ) ) ) TO lt_rows.
    DATA lt_err TYPE zdyn_t_row_error.
    DATA lv_err TYPE string.
    lo_cut->zif_dyn_write_mode~execute(
        EXPORTING iv_table  = 'ZTEST'
                  it_rows   = lt_rows
                  io_struct = get_struct( )
                  it_key    = VALUE #( )
        IMPORTING ev_error      = lv_err
                  et_row_errors = lt_err ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = lines( lt_err ) ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_field_unknown
                                        act = lt_err[ 1 ]-msg_no ).
    cl_abap_unit_assert=>assert_initial( lv_err ).
  ENDMETHOD.

ENDCLASS.
