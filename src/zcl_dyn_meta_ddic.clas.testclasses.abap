CLASS ltcl_meta_literals DEFINITION FINAL
  FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.
  PRIVATE SECTION.
    " 本地测试行结构：覆盖字符/数值/白名单外三类，零 DDIC 依赖
    TYPES: BEGIN OF ty_test_row,
             f_char TYPE c LENGTH 10,
             f_numc TYPE n LENGTH 3,
             f_int  TYPE i,
             f_dec  TYPE p LENGTH 5 DECIMALS 2,
             f_raw  TYPE x LENGTH 4,
           END OF ty_test_row.

    METHODS char_key_escaped FOR TESTING.
    METHODS numc_key_quoted FOR TESTING.
    METHODS int_key_bare FOR TESTING.
    METHODS dec_key_quoted FOR TESTING.
    METHODS multi_key_joined_for_test FOR TESTING.
    METHODS raw_key_rejected FOR TESTING.
    METHODS missing_field_rejected FOR TESTING.
    METHODS empty_key_list_rejected FOR TESTING.
    METHODS literal_char_escaped FOR TESTING.
    METHODS literal_int_bare FOR TESTING.
    METHODS literal_empty_char FOR TESTING.
    METHODS literal_raw_rejected FOR TESTING.
ENDCLASS.

CLASS ltcl_meta_literals IMPLEMENTATION.

  METHOD char_key_escaped.
    " 值里的单引号翻倍转义（转义红线）
    DATA lo_meta TYPE REF TO zif_dyn_table_meta.
    lo_meta = NEW zcl_dyn_meta_ddic( ).
    DATA lr_row TYPE REF TO ty_test_row.
    CREATE DATA lr_row.
    lr_row->f_char = `a'b`.
    DATA lt_key TYPE zif_dyn_table_meta=>tt_key_fields.
    APPEND VALUE #( fieldname = 'F_CHAR' datatype = 'CHAR' ) TO lt_key.
    DATA lv_err TYPE string.
    DATA(lv_where) = lo_meta->build_key_where( EXPORTING it_key   = lt_key
                                                         ir_row   = lr_row
                                               IMPORTING ev_error = lv_err ).
    cl_abap_unit_assert=>assert_initial( lv_err ).
    cl_abap_unit_assert=>assert_equals( exp = |F_CHAR = 'a''b'|
                                        act = lv_where ).
  ENDMETHOD.

  METHOD numc_key_quoted.
    " NUMC 属字符类：加引号；左零不丢
    DATA lo_meta TYPE REF TO zif_dyn_table_meta.
    lo_meta = NEW zcl_dyn_meta_ddic( ).
    DATA lr_row TYPE REF TO ty_test_row.
    CREATE DATA lr_row.
    lr_row->f_numc = '001'.
    DATA lt_key TYPE zif_dyn_table_meta=>tt_key_fields.
    APPEND VALUE #( fieldname = 'F_NUMC' datatype = 'NUMC' ) TO lt_key.
    DATA lv_err TYPE string.
    DATA(lv_where) = lo_meta->build_key_where( EXPORTING it_key   = lt_key
                                                         ir_row   = lr_row
                                               IMPORTING ev_error = lv_err ).
    cl_abap_unit_assert=>assert_initial( lv_err ).
    cl_abap_unit_assert=>assert_equals( exp = `F_NUMC = '001'`
                                        act = lv_where ).
  ENDMETHOD.

  METHOD int_key_bare.
    " 数值白名单裸写，不加引号
    DATA lo_meta TYPE REF TO zif_dyn_table_meta.
    lo_meta = NEW zcl_dyn_meta_ddic( ).
    DATA lr_row TYPE REF TO ty_test_row.
    CREATE DATA lr_row.
    lr_row->f_int = 123.
    DATA lt_key TYPE zif_dyn_table_meta=>tt_key_fields.
    APPEND VALUE #( fieldname = 'F_INT' datatype = 'INT4' ) TO lt_key.
    DATA lv_err TYPE string.
    DATA(lv_where) = lo_meta->build_key_where( EXPORTING it_key   = lt_key
                                                         ir_row   = lr_row
                                               IMPORTING ev_error = lv_err ).
    cl_abap_unit_assert=>assert_initial( lv_err ).
    cl_abap_unit_assert=>assert_equals( exp = 'F_INT = 123'
                                        act = lv_where ).
  ENDMETHOD.

  METHOD dec_key_quoted.
    " DEC 小数走引号字符串字面量（2026-12-15 阶段8 修正：裸小数点会被
    " 动态 SQL 解析器在点号处切开，只有引号字符串可解析）；
    " P 类型内部格式两位小数（'1.5' -> '1.50'），断言用精确相等
    DATA lo_meta TYPE REF TO zif_dyn_table_meta.
    lo_meta = NEW zcl_dyn_meta_ddic( ).
    DATA lr_row TYPE REF TO ty_test_row.
    CREATE DATA lr_row.
    lr_row->f_dec = '1.5'.
    DATA lt_key TYPE zif_dyn_table_meta=>tt_key_fields.
    APPEND VALUE #( fieldname = 'F_DEC' datatype = 'DEC' ) TO lt_key.
    DATA lv_err TYPE string.
    DATA(lv_where) = lo_meta->build_key_where( EXPORTING it_key   = lt_key
                                                         ir_row   = lr_row
                                               IMPORTING ev_error = lv_err ).
    cl_abap_unit_assert=>assert_initial( lv_err ).
    cl_abap_unit_assert=>assert_equals( exp = `F_DEC = '1.50'`
                                        act = lv_where ).
  ENDMETHOD.

  METHOD multi_key_joined_for_test.
    " 多个主键用 AND 连接
    DATA lo_meta TYPE REF TO zif_dyn_table_meta.
    lo_meta = NEW zcl_dyn_meta_ddic( ).
    DATA lr_row TYPE REF TO ty_test_row.
    CREATE DATA lr_row.
    lr_row->f_char = 'AA'.
    lr_row->f_int  = 7.
    DATA lt_key TYPE zif_dyn_table_meta=>tt_key_fields.
    APPEND VALUE #( fieldname = 'F_CHAR' datatype = 'CHAR' ) TO lt_key.
    APPEND VALUE #( fieldname = 'F_INT' datatype = 'INT4' ) TO lt_key.
    DATA lv_err TYPE string.
    DATA(lv_where) = lo_meta->build_key_where( EXPORTING it_key   = lt_key
                                                         ir_row   = lr_row
                                               IMPORTING ev_error = lv_err ).
    cl_abap_unit_assert=>assert_initial( lv_err ).
    cl_abap_unit_assert=>assert_equals( exp = `F_CHAR = 'AA' AND F_INT = 7`
                                        act = lv_where ).
  ENDMETHOD.

  METHOD raw_key_rejected.
    " 白名单外类型（RAW）拒绝进动态语句（539）
    DATA lo_meta TYPE REF TO zif_dyn_table_meta.
    lo_meta = NEW zcl_dyn_meta_ddic( ).
    DATA lr_row TYPE REF TO ty_test_row.
    CREATE DATA lr_row.
    lr_row->f_raw = '01020304'.
    DATA lt_key TYPE zif_dyn_table_meta=>tt_key_fields.
    APPEND VALUE #( fieldname = 'F_RAW' datatype = 'RAW' ) TO lt_key.
    DATA lv_err TYPE string.
    DATA(lv_where) = lo_meta->build_key_where( EXPORTING it_key   = lt_key
                                                         ir_row   = lr_row
                                               IMPORTING ev_error = lv_err ).
    cl_abap_unit_assert=>assert_not_initial( lv_err ).
    cl_abap_unit_assert=>assert_initial( lv_where ).
  ENDMETHOD.

  METHOD missing_field_rejected.
    " 主键字段在行工作区里不存在（540）
    DATA lo_meta TYPE REF TO zif_dyn_table_meta.
    lo_meta = NEW zcl_dyn_meta_ddic( ).
    DATA lr_row TYPE REF TO ty_test_row.
    CREATE DATA lr_row.
    DATA lt_key TYPE zif_dyn_table_meta=>tt_key_fields.
    APPEND VALUE #( fieldname = 'NOPE' datatype = 'CHAR' ) TO lt_key.
    DATA lv_err TYPE string.
    DATA(lv_where) = lo_meta->build_key_where( EXPORTING it_key   = lt_key
                                                         ir_row   = lr_row
                                               IMPORTING ev_error = lv_err ).
    cl_abap_unit_assert=>assert_not_initial( lv_err ).
    cl_abap_unit_assert=>assert_initial( lv_where ).
  ENDMETHOD.

  METHOD empty_key_list_rejected.
    " 空主键清单禁止构造条件（红线 §5.2）
    DATA lo_meta TYPE REF TO zif_dyn_table_meta.
    lo_meta = NEW zcl_dyn_meta_ddic( ).
    DATA lr_row TYPE REF TO ty_test_row.
    CREATE DATA lr_row.
    DATA lt_key TYPE zif_dyn_table_meta=>tt_key_fields.
    DATA lv_err TYPE string.
    DATA(lv_where) = lo_meta->build_key_where( EXPORTING it_key   = lt_key
                                                         ir_row   = lr_row
                                               IMPORTING ev_error = lv_err ).
    cl_abap_unit_assert=>assert_not_initial( lv_err ).
    cl_abap_unit_assert=>assert_initial( lv_where ).
  ENDMETHOD.

  METHOD literal_char_escaped.
    DATA lo_meta TYPE REF TO zif_dyn_table_meta.
    lo_meta = NEW zcl_dyn_meta_ddic( ).
    DATA lv_err TYPE string.
    DATA(lv_lit) = lo_meta->build_literal( EXPORTING iv_value    = `a'b`
                                                     iv_datatype = 'CHAR'
                                           IMPORTING ev_error    = lv_err ).
    cl_abap_unit_assert=>assert_initial( lv_err ).
    cl_abap_unit_assert=>assert_equals( exp = `'a''b'`
                                        act = lv_lit ).
  ENDMETHOD.

  METHOD literal_int_bare.
    DATA lo_meta TYPE REF TO zif_dyn_table_meta.
    lo_meta = NEW zcl_dyn_meta_ddic( ).
    DATA lv_err TYPE string.
    DATA(lv_lit) = lo_meta->build_literal( EXPORTING iv_value    = '42'
                                                     iv_datatype = 'INT4'
                                           IMPORTING ev_error    = lv_err ).
    cl_abap_unit_assert=>assert_initial( lv_err ).
    cl_abap_unit_assert=>assert_equals( exp = '42'
                                        act = lv_lit ).
  ENDMETHOD.

  METHOD literal_empty_char.
    " PATCH 显式置空：字符类空值 -> ''（区别于"不传"）
    DATA lo_meta TYPE REF TO zif_dyn_table_meta.
    lo_meta = NEW zcl_dyn_meta_ddic( ).
    DATA lv_err TYPE string.
    DATA(lv_lit) = lo_meta->build_literal( EXPORTING iv_value    = ``
                                                     iv_datatype = 'CHAR'
                                           IMPORTING ev_error    = lv_err ).
    cl_abap_unit_assert=>assert_initial( lv_err ).
    cl_abap_unit_assert=>assert_equals( exp = `''`
                                        act = lv_lit ).
  ENDMETHOD.

  METHOD literal_raw_rejected.
    DATA lo_meta TYPE REF TO zif_dyn_table_meta.
    lo_meta = NEW zcl_dyn_meta_ddic( ).
    DATA lv_err TYPE string.
    DATA(lv_lit) = lo_meta->build_literal( EXPORTING iv_value    = '01020304'
                                                     iv_datatype = 'RAW'
                                           IMPORTING ev_error    = lv_err ).
    cl_abap_unit_assert=>assert_not_initial( lv_err ).
    cl_abap_unit_assert=>assert_initial( lv_lit ).
  ENDMETHOD.

ENDCLASS.
