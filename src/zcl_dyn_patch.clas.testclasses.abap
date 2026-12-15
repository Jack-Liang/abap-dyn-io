* META 替身：记录 build_key_where 收到的行值；build_literal 复刻真实
* 行为的最小集（字符类加引号转义 / 数值裸写 / 白名单外报错）——
* PATCH 的断言验证的是"组合"（字段名 = 替身字面量 + 逗号拼接），
* 转义本身在 META_DDIC 的单测里验证
CLASS lcl_meta_stub DEFINITION FINAL CREATE PUBLIC.
  PUBLIC SECTION.
    INTERFACES zif_dyn_table_meta.
    DATA: mv_key_char TYPE string,
          mv_key_int  TYPE string.
ENDCLASS.

CLASS lcl_meta_stub IMPLEMENTATION.

  METHOD zif_dyn_table_meta~get_table_meta.
    CLEAR rs_meta.
  ENDMETHOD.

  METHOD zif_dyn_table_meta~get_key_fields.
    CLEAR rt_keys.
  ENDMETHOD.

  METHOD zif_dyn_table_meta~get_struct_descr.
    CLEAR: ro_struct, ev_error.
  ENDMETHOD.

  METHOD zif_dyn_table_meta~build_key_where.
    FIELD-SYMBOLS: <ls_row> TYPE any,
                   <lv>     TYPE any.
    CLEAR ev_error.
    ASSIGN ir_row->* TO <ls_row>.
    IF sy-subrc <> 0.
      ev_error = 'stub: bind failed'.
      RETURN.
    ENDIF.
    ASSIGN COMPONENT 'F_CHAR' OF STRUCTURE <ls_row> TO <lv>.
    IF sy-subrc = 0. mv_key_char = <lv>. ENDIF.
    ASSIGN COMPONENT 'F_INT' OF STRUCTURE <ls_row> TO <lv>.
    IF sy-subrc = 0. mv_key_int = <lv>. ENDIF.
    CONDENSE mv_key_int.   " i->string 的尾随空格归一（真实 META 对数值也做 CONDENSE）
    rv_where = |F_CHAR = '{ mv_key_char }' AND F_INT = { mv_key_int }|.
  ENDMETHOD.

  METHOD zif_dyn_table_meta~build_literal.
    CLEAR ev_error.
    CASE iv_datatype.
      WHEN 'CHAR' OR 'NUMC'.
        DATA lv TYPE string.
        lv = iv_value.
        REPLACE ALL OCCURRENCES OF '''' IN lv WITH ''''''.
        rv_literal = |'{ lv }'|.
      WHEN 'INT4' OR 'INT1' OR 'INT2' OR 'INT8'.
        rv_literal = iv_value.
      WHEN 'DEC' OR 'CURR' OR 'QUAN'.
        rv_literal = |'{ iv_value }'|.
      WHEN OTHERS.
        ev_error = 'stub: unsupported type'.
    ENDCASE.
  ENDMETHOD.

ENDCLASS.


CLASS ltcl_patch_build DEFINITION FINAL
  FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.
  PRIVATE SECTION.
    DATA mo_struct TYPE REF TO cl_abap_structdescr.

    METHODS get_struct RETURNING VALUE(ro_struct) TYPE REF TO cl_abap_structdescr.
    METHODS get_stub RETURNING VALUE(ro_stub) TYPE REF TO lcl_meta_stub.
    METHODS set_clause_escaped FOR TESTING.
    METHODS set_clause_empty_is_set_null FOR TESTING.
    METHODS set_clause_multi_comma FOR TESTING.
    METHODS set_clause_missing_field FOR TESTING.
    METHODS set_clause_skips_key_fields FOR TESTING.
    METHODS set_clause_unsupported FOR TESTING.
    METHODS where_from_converted_row FOR TESTING.
ENDCLASS.

CLASS ltcl_patch_build IMPLEMENTATION.

  METHOD get_struct.
    IF mo_struct IS INITIAL.
      mo_struct = cl_abap_structdescr=>create(
        VALUE #( ( name = 'MANDT'  type = cl_abap_elemdescr=>get_c( 3 ) )
                 ( name = 'F_CHAR' type = cl_abap_elemdescr=>get_c( 10 ) )
                 ( name = 'F_INT'  type = cl_abap_elemdescr=>get_i( ) ) ) ).
    ENDIF.
    ro_struct = mo_struct.
  ENDMETHOD.

  METHOD get_stub.
    ro_stub = NEW lcl_meta_stub( ).
  ENDMETHOD.

  METHOD set_clause_escaped.
    " SET 值经 META 替身构造：单引号翻倍（转义红线，PATCH 不直拼）
    DATA lo_cut TYPE REF TO zcl_dyn_patch.
    lo_cut = NEW zcl_dyn_patch( io_meta = get_stub( ) ).
    DATA lt_pairs TYPE zif_dyn_row_source=>tt_pairs.
    INSERT VALUE #( name = 'F_CHAR' value = `a'b` ) INTO TABLE lt_pairs.
    DATA lv_err TYPE string.
    DATA lt_set TYPE string_table.
    lo_cut->build_set_clause( EXPORTING iv_table  = '-'
                                        it_pairs  = lt_pairs
                                        it_key    = VALUE #( )
                                        io_struct = get_struct( )
                              IMPORTING ev_error  = lv_err
                                        et_set    = lt_set ).
    cl_abap_unit_assert=>assert_initial( lv_err ).
    cl_abap_unit_assert=>assert_equals( exp = |F_CHAR = 'a''b'|
                                        act = lt_set[ 1 ] ).
  ENDMETHOD.

  METHOD set_clause_empty_is_set_null.
    " PATCH 显式置空：空串 -> ''（区别于"不传"——不传的字段不在 SET 里）
    DATA lo_cut TYPE REF TO zcl_dyn_patch.
    lo_cut = NEW zcl_dyn_patch( io_meta = get_stub( ) ).
    DATA lt_pairs TYPE zif_dyn_row_source=>tt_pairs.
    INSERT VALUE #( name = 'F_CHAR' value = `` ) INTO TABLE lt_pairs.
    DATA lv_err TYPE string.
    DATA lt_set TYPE string_table.
    lo_cut->build_set_clause( EXPORTING iv_table  = '-'
                                        it_pairs  = lt_pairs
                                        it_key    = VALUE #( )
                                        io_struct = get_struct( )
                              IMPORTING ev_error  = lv_err
                                        et_set    = lt_set ).
    cl_abap_unit_assert=>assert_initial( lv_err ).
    cl_abap_unit_assert=>assert_equals( exp = `F_CHAR = ''`
                                        act = lt_set[ 1 ] ).
  ENDMETHOD.

  METHOD set_clause_multi_comma.
    " 多字段 SET：后续行带前导逗号（动态令牌表按空格拼接）
    DATA lo_cut TYPE REF TO zcl_dyn_patch.
    lo_cut = NEW zcl_dyn_patch( io_meta = get_stub( ) ).
    DATA lt_pairs TYPE zif_dyn_row_source=>tt_pairs.
    INSERT VALUE #( name = 'F_CHAR' value = 'a' ) INTO TABLE lt_pairs.
    INSERT VALUE #( name = 'F_INT' value = '42' ) INTO TABLE lt_pairs.
    DATA lv_err TYPE string.
    DATA lt_set TYPE string_table.
    lo_cut->build_set_clause( EXPORTING iv_table  = '-'
                                        it_pairs  = lt_pairs
                                        it_key    = VALUE #( )
                                        io_struct = get_struct( )
                              IMPORTING ev_error  = lv_err
                                        et_set    = lt_set ).
    cl_abap_unit_assert=>assert_initial( lv_err ).
    cl_abap_unit_assert=>assert_equals( exp = 2 act = lines( lt_set ) ).
    cl_abap_unit_assert=>assert_equals( exp = 'F_CHAR = ''a''' act = lt_set[ 1 ] ).
    cl_abap_unit_assert=>assert_equals( exp = ', F_INT = 42' act = lt_set[ 2 ] ).
  ENDMETHOD.

  METHOD set_clause_skips_key_fields.
    " 键字段不可 UPDATE SET：P 报文里给的键字段只进 WHERE，不出现在 SET
    DATA lo_cut TYPE REF TO zcl_dyn_patch.
    lo_cut = NEW zcl_dyn_patch( io_meta = get_stub( ) ).
    DATA lt_pairs TYPE zif_dyn_row_source=>tt_pairs.
    INSERT VALUE #( name = 'MANDT' value = '001' ) INTO TABLE lt_pairs.
    INSERT VALUE #( name = 'F_CHAR' value = 'x' ) INTO TABLE lt_pairs.
    DATA lt_key TYPE zif_dyn_table_meta=>tt_key_fields.
    APPEND VALUE #( fieldname = 'MANDT' datatype = 'CLNT' ) TO lt_key.
    DATA lv_err TYPE string.
    DATA lt_set TYPE string_table.
    lo_cut->build_set_clause( EXPORTING iv_table  = '-'
                                        it_pairs  = lt_pairs
                                        it_key    = lt_key
                                        io_struct = get_struct( )
                              IMPORTING ev_error  = lv_err
                                        et_set    = lt_set ).
    cl_abap_unit_assert=>assert_initial( lv_err ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = lines( lt_set ) ).
    cl_abap_unit_assert=>assert_equals( exp = 'F_CHAR = ''x''' act = lt_set[ 1 ] ).
  ENDMETHOD.

  METHOD set_clause_missing_field.
    " 给定字段在结构里不存在 -> 518 文本进 ev_error
    DATA lo_cut TYPE REF TO zcl_dyn_patch.
    lo_cut = NEW zcl_dyn_patch( io_meta = get_stub( ) ).
    DATA lt_pairs TYPE zif_dyn_row_source=>tt_pairs.
    INSERT VALUE #( name = 'NOPE' value = 'x' ) INTO TABLE lt_pairs.
    DATA lv_err TYPE string.
    DATA lt_set TYPE string_table.
    lo_cut->build_set_clause( EXPORTING iv_table  = '-'
                                        it_pairs  = lt_pairs
                                        it_key    = VALUE #( )
                                        io_struct = get_struct( )
                              IMPORTING ev_error  = lv_err
                                        et_set    = lt_set ).
    cl_abap_unit_assert=>assert_not_initial( lv_err ).
    cl_abap_unit_assert=>assert_initial( lt_set ).
  ENDMETHOD.

  METHOD set_clause_unsupported.
    " 白名单外型别（RAW）：替身拒绝 -> ev_error
    DATA lo_cut TYPE REF TO zcl_dyn_patch.
    lo_cut = NEW zcl_dyn_patch( io_meta = get_stub( ) ).
    DATA lo_struct TYPE REF TO cl_abap_structdescr.
    lo_struct = cl_abap_structdescr=>create(
      VALUE #( ( name = 'F_RAW' type = cl_abap_elemdescr=>get_x( 4 ) ) ) ).
    DATA lt_pairs TYPE zif_dyn_row_source=>tt_pairs.
    INSERT VALUE #( name = 'F_RAW' value = '01020304' ) INTO TABLE lt_pairs.
    DATA lv_err TYPE string.
    DATA lt_set TYPE string_table.
    lo_cut->build_set_clause( EXPORTING iv_table  = '-'
                                        it_pairs  = lt_pairs
                                        it_key    = VALUE #( )
                                        io_struct = lo_struct
                              IMPORTING ev_error  = lv_err
                                        et_set    = lt_set ).
    cl_abap_unit_assert=>assert_not_initial( lv_err ).
  ENDMETHOD.

  METHOD where_from_converted_row.
    FIELD-SYMBOLS:                     <ls_line> TYPE any,
                    <lv> TYPE any.
    " WHERE 经 META 的 build_key_where：替身收到的行值 = 转换后的值
    " （MANDT 兜底已填），不 SELECT 原行
    DATA lo_cut TYPE REF TO zcl_dyn_patch.
    DATA lo_stub TYPE REF TO lcl_meta_stub.
    lo_stub = get_stub( ).
    lo_cut = NEW zcl_dyn_patch( io_meta = lo_stub ).
    DATA lr_line TYPE REF TO data.
    DATA lo_struct TYPE REF TO cl_abap_structdescr.
    lo_struct = get_struct( ).
    CREATE DATA lr_line TYPE HANDLE lo_struct.
    ASSIGN lr_line->* TO <ls_line>.
    ASSIGN COMPONENT 'F_CHAR' OF STRUCTURE <ls_line> TO <lv>.
    <lv> = 'K'.
    ASSIGN COMPONENT 'F_INT' OF STRUCTURE <ls_line> TO <lv>.
    <lv> = 1.
    DATA it_key TYPE zif_dyn_table_meta=>tt_key_fields.
    APPEND VALUE #( fieldname = 'F_CHAR' datatype = 'CHAR' ) TO it_key.
    APPEND VALUE #( fieldname = 'F_INT' datatype = 'INT4' ) TO it_key.
    DATA lv_err TYPE string.
    DATA lv_where TYPE string.
    lo_cut->build_row_where( EXPORTING ir_row   = lr_line
                                       it_key   = it_key
                             IMPORTING ev_error = lv_err
                                       ev_where = lv_where ).
    cl_abap_unit_assert=>assert_initial( lv_err ).
    cl_abap_unit_assert=>assert_equals( exp = `F_CHAR = 'K' AND F_INT = 1`
                                        act = lv_where ).
    cl_abap_unit_assert=>assert_equals( exp = 'K' act = lo_stub->mv_key_char ).
    cl_abap_unit_assert=>assert_equals( exp = '1' act = lo_stub->mv_key_int ).
  ENDMETHOD.

ENDCLASS.
