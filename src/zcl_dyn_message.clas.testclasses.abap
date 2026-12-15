CLASS ltcl_dyn_message DEFINITION FINAL
  FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.
  PRIVATE SECTION.
    METHODS texts_from_t100 FOR TESTING.
    METHODS placeholders_in_order FOR TESTING.
    METHODS detail_appended_in_full FOR TESTING.
    METHODS every_t100_number_resolves FOR TESTING.
    METHODS fill_envelope_error FOR TESTING.
    METHODS fill_envelope_text FOR TESTING.
ENDCLASS.

CLASS ltcl_dyn_message IMPLEMENTATION.
  METHOD texts_from_t100.
    " 期望值用 MESSAGE ... INTO 现取，测试不依赖登录语言；
    " v2 无前缀协议（D3）：成败看信封字段，文本就是 T100 原文
    DATA lv_msg TYPE string.
    DATA(lv_text) = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_table_empty ).
    MESSAGE ID 'ZDYN_MSG' TYPE 'E' NUMBER '500' INTO lv_msg.
    cl_abap_unit_assert=>assert_equals( exp = lv_msg act = lv_text ).

    lv_text = zcl_dyn_message=>success( iv_no = zif_dyn_msg_no=>c_no_ok_submitted
                                        iv_v1 = 'T1' iv_v2 = 'M' iv_v3 = 3 ).
    MESSAGE ID 'ZDYN_MSG' TYPE 'S' NUMBER '534' WITH 'T1' 'M' 3 INTO lv_msg.
    cl_abap_unit_assert=>assert_equals( exp = lv_msg act = lv_text ).
  ENDMETHOD.

  METHOD placeholders_in_order.
    " 实参不限类型：整数、日期按内部格式进文本，整数不留尾随空格
    " a4h/816 注意：CP 模式的尾随空格会被切掉（'* ' 等效 '*'，永真），
    " 判断"以空格结尾"必须直接取末字符比较
    DATA lv_date TYPE d VALUE '20260412'.
    DATA(lv_text) = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_row_limit
                                            iv_v1 = 'T' iv_v2 = 1000 ).
    cl_abap_unit_assert=>assert_false( xsdbool( lv_text IS NOT INITIAL
      AND substring( val = lv_text off = strlen( lv_text ) - 1 len = 1 ) = space ) ).
    IF sy-langu = 'E'.
      cl_abap_unit_assert=>assert_equals( exp = 'Too many rows, limit for T is 1000'
                                          act = lv_text ).
    ENDIF.

    lv_text = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_rule_expired
                                      iv_v1 = 'T' iv_v2 = lv_date ).
    cl_abap_unit_assert=>assert_true( xsdbool( lv_text CS '20260412' ) ).
    " 占位符比实参多时多出来的留空，不串位
    lv_text = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_no_key_field iv_v1 = 7 ).
    cl_abap_unit_assert=>assert_true( xsdbool( lv_text CS 'Row 7 table ' ) ).
  ENDMETHOD.

  METHOD detail_appended_in_full.
    " 占位符实参只保留前 50 个字符；需要完整回显的长文本走 iv_detail
    DATA lv_long TYPE string.
    DATA lv_tail TYPE string.
    lv_long = 'abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'
              && 'abcdefghijklmnopqrstuvwxyz0123456789'.
    lv_tail = substring( val = lv_long off = 50 ).
    DATA(lv_text) = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_rowtype_failed
                                            iv_v1 = 'T' iv_detail = lv_long ).
    cl_abap_unit_assert=>assert_true( xsdbool( lv_text CS lv_tail ) ).
    cl_abap_unit_assert=>assert_true( xsdbool( lv_text CP 'Build row type of T failed: *' ) ).
  ENDMETHOD.

  METHOD every_t100_number_resolves.
    " 消息号在 T100 里不存在时 MESSAGE 不报错，文本会退化成
    " "TYPE:ID:NUMBER 参数"。把 ZDYN_MSG 的每个消息号都取一遍兜底
    " 类型显式声明：T100-MSGNR 是 CHAR3（数据元素 MSGNR），方法参数
    " 是 NUMC3（SYMSGNO）——816 严格检查要求 SELECT 目标行类型精确
    " 匹配，且 C3→N3 传参需 CONV
    DATA lt_msgnr TYPE STANDARD TABLE OF msgnr WITH DEFAULT KEY.
    DATA lv_msgnr TYPE msgnr.
    SELECT msgnr FROM t100
      WHERE arbgb = 'ZDYN_MSG' AND sprsl = @sy-langu
      INTO TABLE @lt_msgnr.
    cl_abap_unit_assert=>assert_not_initial( lt_msgnr ).
    LOOP AT lt_msgnr INTO lv_msgnr.
      DATA(lv_text) = zcl_dyn_message=>error( iv_no = CONV symsgno( lv_msgnr ) ).
      cl_abap_unit_assert=>assert_false( xsdbool( lv_text CS 'ZDYN_MSG:' ) ).
      " v2：无前缀协议，任何号都不该带 "E: " / "OK: " 前缀
      cl_abap_unit_assert=>assert_false( xsdbool( lv_text CP 'E: *' ) ).
      cl_abap_unit_assert=>assert_false( xsdbool( lv_text CP 'OK: *' ) ).
      cl_abap_unit_assert=>assert_not_initial( lv_text ).
    ENDLOOP.
  ENDMETHOD.

  METHOD fill_envelope_error.
    " 信封失败侧统一出口：success=空 + msg_no + 渲染文本（编排器
    " fail 的唯一事实源，评审 2026-12-15 P3）
    " 号用 503（T100 带 1 个占位符）：500 无占位符，WITH 会吃 SLIN 0601
    DATA ls_result TYPE zdyn_s_result.
    zcl_dyn_message=>fill_error( EXPORTING iv_no    = zif_dyn_msg_no=>c_no_table_missing
                                           iv_v1    = 'T1'
                                 CHANGING  cs_result = ls_result ).
    cl_abap_unit_assert=>assert_initial( ls_result-success ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_table_missing act = ls_result-msg_no ).
    DATA lv_msg TYPE string.
    MESSAGE ID 'ZDYN_MSG' TYPE 'E' NUMBER '503' WITH 'T1' INTO lv_msg.
    cl_abap_unit_assert=>assert_equals( exp = lv_msg act = ls_result-message ).
  ENDMETHOD.

  METHOD fill_envelope_text.
    " 文本型错误：msg_no='000'，原话直填
    DATA ls_result TYPE zdyn_s_result.
    zcl_dyn_message=>fill_text( EXPORTING iv_message = 'parser said no'
                                CHANGING  cs_result  = ls_result ).
    cl_abap_unit_assert=>assert_initial( ls_result-success ).
    cl_abap_unit_assert=>assert_equals( exp = '000' act = ls_result-msg_no ).
    cl_abap_unit_assert=>assert_equals( exp = 'parser said no' act = ls_result-message ).
  ENDMETHOD.
ENDCLASS.
