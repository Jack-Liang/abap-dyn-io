*----------------------------------------------------------------------*
* ZCL_DYN_CHECK 单测：纯逻辑助手（DB 读取路径由部署自举冒烟覆盖——
* 新系统上 ZFM_DYN_CHECK 的第一次调用即冒烟本身）
*----------------------------------------------------------------------*
CLASS ltcl_check_eval DEFINITION FINAL
  FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.
  PRIVATE SECTION.
    METHODS rules_empty FOR TESTING.
    METHODS rules_no_query FOR TESTING.
    METHODS rules_no_write FOR TESTING.
    METHODS rules_ok FOR TESTING.
    METHODS msg_count_ok FOR TESTING.
    METHODS msg_count_drift FOR TESTING.
ENDCLASS.

CLASS ltcl_check_eval IMPLEMENTATION.

  METHOD rules_empty.
    " 空表：query 关闸 + writer 全拒（按 client 播种提示）
    DATA lv_s TYPE char1.
    DATA lv_d TYPE string.
    zcl_dyn_check=>eval_rules( EXPORTING iv_total  = 0
                                         iv_write  = 0
                                         iv_query  = 0
                               IMPORTING ev_status = lv_s
                                         ev_detail = lv_d ).
    cl_abap_unit_assert=>assert_equals( exp = zcl_dyn_check=>c_st_warn act = lv_s ).
    cl_abap_unit_assert=>assert_true( xsdbool( lv_d CS 'empty' ) ).
  ENDMETHOD.

  METHOD rules_no_query.
    " 有总量但无 QUERY_ALLOW 行：query 当前全拒
    DATA lv_s TYPE char1.
    DATA lv_d TYPE string.
    zcl_dyn_check=>eval_rules( EXPORTING iv_total  = 5
                                         iv_write  = 3
                                         iv_query  = 0
                               IMPORTING ev_status = lv_s
                                         ev_detail = lv_d ).
    cl_abap_unit_assert=>assert_equals( exp = zcl_dyn_check=>c_st_warn act = lv_s ).
    cl_abap_unit_assert=>assert_true( xsdbool( lv_d CS 'QUERY_ALLOW' ) ).
  ENDMETHOD.

  METHOD rules_no_write.
    " 有总量但无 WRITE_ALLOW 行：writer 全拒
    DATA lv_s TYPE char1.
    DATA lv_d TYPE string.
    zcl_dyn_check=>eval_rules( EXPORTING iv_total  = 5
                                         iv_write  = 0
                                         iv_query  = 2
                               IMPORTING ev_status = lv_s
                                         ev_detail = lv_d ).
    cl_abap_unit_assert=>assert_equals( exp = zcl_dyn_check=>c_st_warn act = lv_s ).
    cl_abap_unit_assert=>assert_true( xsdbool( lv_d CS 'WRITE_ALLOW' ) ).
  ENDMETHOD.

  METHOD rules_ok.
    " 三项俱全：O + 覆盖面摘要
    DATA lv_s TYPE char1.
    DATA lv_d TYPE string.
    zcl_dyn_check=>eval_rules( EXPORTING iv_total  = 5
                                         iv_write  = 3
                                         iv_query  = 2
                               IMPORTING ev_status = lv_s
                                         ev_detail = lv_d ).
    cl_abap_unit_assert=>assert_equals( exp = zcl_dyn_check=>c_st_ok act = lv_s ).
    cl_abap_unit_assert=>assert_true( xsdbool( lv_d CS 'total=5' ) ).
  ENDMETHOD.

  METHOD msg_count_ok.
    " T100 计数 = 预期清单：O
    DATA lv_s TYPE char1.
    DATA lv_d TYPE string.
    zcl_dyn_check=>eval_msg_count( EXPORTING iv_count  = zcl_dyn_check=>c_exp_msg_total
                                   IMPORTING ev_status = lv_s
                                             ev_detail = lv_d ).
    cl_abap_unit_assert=>assert_equals( exp = zcl_dyn_check=>c_st_ok act = lv_s ).
  ENDMETHOD.

  METHOD msg_count_drift.
    " 计数偏差（少 1）：F——号段 XML 与常量池漂移
    DATA lv_s TYPE char1.
    DATA lv_d TYPE string.
    zcl_dyn_check=>eval_msg_count( EXPORTING iv_count  = zcl_dyn_check=>c_exp_msg_total - 1
                                   IMPORTING ev_status = lv_s
                                             ev_detail = lv_d ).
    cl_abap_unit_assert=>assert_equals( exp = zcl_dyn_check=>c_st_fail act = lv_s ).
    cl_abap_unit_assert=>assert_true( xsdbool( lv_d CS 'drift' ) ).
  ENDMETHOD.

ENDCLASS.
