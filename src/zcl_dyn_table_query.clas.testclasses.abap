* ===== 测试替身：规则/授权/元数据全替身，零 DDIC 依赖 =================
CLASS lcl_qmeta_stub DEFINITION FINAL CREATE PUBLIC.
  PUBLIC SECTION.
    INTERFACES zif_dyn_table_meta.
    DATA mv_exists TYPE abap_bool.
    DATA mv_tabclass TYPE dd02l-tabclass.
    DATA mv_authgrp TYPE dd02l-authclass.
    DATA mt_keys TYPE zif_dyn_table_meta=>tt_key_fields.
    DATA mo_struct TYPE REF TO cl_abap_structdescr.
ENDCLASS.

CLASS lcl_qmeta_stub IMPLEMENTATION.
  METHOD zif_dyn_table_meta~get_table_meta.
    rs_meta-exists = mv_exists.
    rs_meta-tabclass = mv_tabclass.
    rs_meta-authgrp = mv_authgrp.
  ENDMETHOD.
  METHOD zif_dyn_table_meta~get_key_fields.
    rt_keys = mt_keys.
  ENDMETHOD.
  METHOD zif_dyn_table_meta~get_struct_descr.
    CLEAR ev_error.
    IF mo_struct IS NOT BOUND.
      mo_struct = cl_abap_structdescr=>create(
        VALUE #( ( name = 'F_CHAR' type = cl_abap_elemdescr=>get_c( 10 ) )
                 ( name = 'F_INT'  type = cl_abap_elemdescr=>get_i( ) ) ) ).
    ENDIF.
    ro_struct = mo_struct.
  ENDMETHOD.
  METHOD zif_dyn_table_meta~build_key_where.
    CLEAR ev_error.
  ENDMETHOD.
  METHOD zif_dyn_table_meta~build_literal.
    CLEAR ev_error.
  ENDMETHOD.
ENDCLASS.

CLASS lcl_qrules_stub DEFINITION FINAL CREATE PUBLIC.
  PUBLIC SECTION.
    INTERFACES zif_dyn_rule_source.
    DATA mv_allowed TYPE abap_bool.
    DATA mv_no TYPE symsgno.
    DATA mv_query_max TYPE i.
ENDCLASS.

CLASS lcl_qrules_stub IMPLEMENTATION.
  METHOD zif_dyn_rule_source~get_write_rule.
    CLEAR ev_no.
  ENDMETHOD.
  METHOD zif_dyn_rule_source~check_query_allowed.
    rv_allowed = mv_allowed.
    ev_no = mv_no.
  ENDMETHOD.
  METHOD zif_dyn_rule_source~get_query_max.
    rv_max = mv_query_max.
  ENDMETHOD.
ENDCLASS.

CLASS lcl_qauth_stub DEFINITION FINAL CREATE PUBLIC.
  PUBLIC SECTION.
    INTERFACES zif_dyn_authority.
    DATA mv_ok TYPE abap_bool.
ENDCLASS.

CLASS lcl_qauth_stub IMPLEMENTATION.
  METHOD zif_dyn_authority~check_tabu_write.
    CLEAR rv_ok.
  ENDMETHOD.
  METHOD zif_dyn_authority~check_tabu_read.
    rv_ok = mv_ok.
  ENDMETHOD.
  METHOD zif_dyn_authority~check_s_develop.
    CLEAR rv_ok.
  ENDMETHOD.
ENDCLASS.

CLASS lcl_qaudit_stub DEFINITION FINAL CREATE PUBLIC.
  PUBLIC SECTION.
    INTERFACES zif_dyn_audit.
ENDCLASS.

CLASS lcl_qaudit_stub IMPLEMENTATION.
  METHOD zif_dyn_audit~log_call.
    rv_log_id = 'TESTLOG'.
  ENDMETHOD.
ENDCLASS.

CLASS ltcl_query_flow DEFINITION FINAL
  FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.
  PRIVATE SECTION.
    DATA mo_meta TYPE REF TO lcl_qmeta_stub.
    DATA mo_rules TYPE REF TO lcl_qrules_stub.
    DATA mo_auth TYPE REF TO lcl_qauth_stub.
    DATA mo_cut TYPE REF TO zcl_dyn_table_query.

    METHODS setup.
    METHODS t_table_empty FOR TESTING.
    METHODS t_not_whitelisted FOR TESTING.
    METHODS t_blacklisted FOR TESTING.
    METHODS t_self_query FOR TESTING.
    METHODS t_no_auth FOR TESTING.
    METHODS t_table_missing FOR TESTING.
    METHODS t_unknown_field FOR TESTING.
    METHODS t_no_data FOR TESTING.
    METHODS t_order_by_stable FOR TESTING.
    METHODS t_limit_cap FOR TESTING.
    METHODS t_not_transp FOR TESTING.
ENDCLASS.

CLASS ltcl_query_flow IMPLEMENTATION.

  METHOD setup.
    mo_meta = NEW lcl_qmeta_stub( ).
    mo_rules = NEW lcl_qrules_stub( ).
    mo_auth = NEW lcl_qauth_stub( ).
    " 缺省全绿基线：白名单放行、有 03 授权、表存在
    mo_rules->mv_allowed = abap_true.
    mo_rules->mv_no = '000'.
    mo_auth->mv_ok = abap_true.
    mo_meta->mv_exists = abap_true.
    mo_meta->mv_tabclass = 'TRANSP'.
    mo_meta->mv_authgrp = '00'.
    APPEND VALUE #( fieldname = 'F_CHAR' datatype = 'CHAR' ) TO mo_meta->mt_keys.
    APPEND VALUE #( fieldname = 'F_INT' datatype = 'INT4' ) TO mo_meta->mt_keys.
    mo_cut = zcl_dyn_table_query=>create( io_meta  = mo_meta
                                          io_rules = mo_rules
                                          io_auth  = mo_auth
                                          io_audit = NEW lcl_qaudit_stub( ) ).
  ENDMETHOD.

  METHOD t_table_empty.
    DATA ls_res TYPE zdyn_s_result.
    DATA lv_data TYPE string.
    mo_cut->query( EXPORTING iv_table = '' IMPORTING es_result = ls_res ev_data = lv_data ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_q_table_empty act = ls_res-msg_no ).
    cl_abap_unit_assert=>assert_initial( lv_data ).
  ENDMETHOD.

  METHOD t_not_whitelisted.
    " 清空 = 关闸：无白名单命中 -> 607（文本型号码由规则层给）
    mo_rules->mv_allowed = abap_false.
    mo_rules->mv_no = zif_dyn_msg_no=>c_no_q_not_whitelisted.
    DATA ls_res TYPE zdyn_s_result.
    DATA lv_data TYPE string.
    mo_cut->query( EXPORTING iv_table = 'SFLIGHT' IMPORTING es_result = ls_res ev_data = lv_data ).
    cl_abap_unit_assert=>assert_false( ls_res-success ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_q_not_whitelisted act = ls_res-msg_no ).
    cl_abap_unit_assert=>assert_initial( lv_data ).
  ENDMETHOD.

  METHOD t_blacklisted.
    " 黑名单优先 -> 608
    mo_rules->mv_allowed = abap_false.
    mo_rules->mv_no = zif_dyn_msg_no=>c_no_q_blacklisted.
    DATA ls_res TYPE zdyn_s_result.
    mo_cut->query( EXPORTING iv_table = 'PA0008' IMPORTING es_result = ls_res ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_q_blacklisted act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_self_query.
    " 自引用 -> 610（规则层拒绝）
    mo_rules->mv_allowed = abap_false.
    mo_rules->mv_no = zif_dyn_msg_no=>c_no_q_rules_self_query.
    DATA ls_res TYPE zdyn_s_result.
    mo_cut->query( EXPORTING iv_table = 'ZDYN_TAB_RULES' IMPORTING es_result = ls_res ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_q_rules_self_query act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_no_auth.
    " D7 新增：S_TABU_DIS 03 授权 -> 609
    mo_auth->mv_ok = abap_false.
    DATA ls_res TYPE zdyn_s_result.
    mo_cut->query( EXPORTING iv_table = 'SFLIGHT' IMPORTING es_result = ls_res ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_q_tabu_read_missing act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_table_missing.
    mo_meta->mv_exists = abap_false.
    DATA ls_res TYPE zdyn_s_result.
    mo_cut->query( EXPORTING iv_table = 'ZNOPE' IMPORTING es_result = ls_res ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_q_table_missing act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_unknown_field.
    " 字段子集里的未知字段 -> 602
    DATA lt_fnames TYPE zdyn_t_fieldname.
    APPEND 'F_CHAR' TO lt_fnames.
    APPEND 'NOPE' TO lt_fnames.
    DATA ls_res TYPE zdyn_s_result.
    DATA lv_data TYPE string.
    DATA lt_fields TYPE zdyn_t_field_meta.
    mo_cut->query( EXPORTING iv_table = 'ZT' it_fieldnames = lt_fnames
                   IMPORTING es_result = ls_res ev_data = lv_data et_fields = lt_fields ).
    cl_abap_unit_assert=>assert_false( ls_res-success ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_q_field_unknown act = ls_res-msg_no ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls_res-message CS 'NOPE' ) ).
  ENDMETHOD.

  METHOD t_no_data.
    " NO_DATA：元数据回填路径走通（替身本地结构无 DDIC -> et_fields 空
    " 为预期），数据为空数组，信封 611
    DATA ls_res TYPE zdyn_s_result.
    DATA lv_data TYPE string.
    DATA lt_fields TYPE zdyn_t_field_meta.
    mo_cut->query( EXPORTING iv_table = 'ZT' iv_no_data = abap_true
                   IMPORTING es_result = ls_res ev_data = lv_data et_fields = lt_fields ).
    cl_abap_unit_assert=>assert_true( ls_res-success ).
    cl_abap_unit_assert=>assert_equals( exp = '[]' act = lv_data ).
    cl_abap_unit_assert=>assert_equals( exp = 0 act = ls_res-count ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_q_ok act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_not_transp.
    " D11：仅 TRANSP+VIEW 可查，POOL/CLUSTER 等拒绝（612）
    mo_meta->mv_tabclass = 'CLUSTER'.
    DATA ls_res TYPE zdyn_s_result.
    mo_cut->query( EXPORTING iv_table = 'ZCLUSTER' IMPORTING es_result = ls_res ).
    cl_abap_unit_assert=>assert_false( ls_res-success ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_q_not_transp act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_order_by_stable.
    " D9 稳定排序：主键列在前 + 所选列去重续后
    DATA lt_keys TYPE zif_dyn_table_meta=>tt_key_fields.
    APPEND VALUE #( fieldname = 'F_CHAR' ) TO lt_keys.
    APPEND VALUE #( fieldname = 'F_INT' ) TO lt_keys.
    DATA lt_selected TYPE string_table.
    APPEND 'F_INT' TO lt_selected.
    APPEND 'F_CHAR' TO lt_selected.
    APPEND 'F_EXTRA' TO lt_selected.
    DATA(lt_order) = mo_cut->build_order_by( it_key = lt_keys it_selected = lt_selected ).
    cl_abap_unit_assert=>assert_equals( exp = 3 act = lines( lt_order ) ).
    cl_abap_unit_assert=>assert_equals( exp = 'F_CHAR' act = lt_order[ 1 ] ).
    cl_abap_unit_assert=>assert_equals( exp = 'F_INT' act = lt_order[ 2 ] ).
    cl_abap_unit_assert=>assert_equals( exp = 'F_EXTRA' act = lt_order[ 3 ] ).
  ENDMETHOD.

  METHOD t_limit_cap.
    " QUERY_MAX_ROW 只降不升：请求与按表上限取小；0 = 默认 100000
    cl_abap_unit_assert=>assert_equals( exp = 5 act = mo_cut->compute_limit( iv_rowcount = 0 iv_query_max = 5 ) ).
    cl_abap_unit_assert=>assert_equals( exp = 100 act = mo_cut->compute_limit( iv_rowcount = 100 iv_query_max = 0 ) ).
    cl_abap_unit_assert=>assert_equals( exp = zcl_dyn_table_query=>c_default_max
                                        act = mo_cut->compute_limit( iv_rowcount = 0 iv_query_max = 0 ) ).
    cl_abap_unit_assert=>assert_equals( exp = 3 act = mo_cut->compute_limit( iv_rowcount = 3 iv_query_max = 10 ) ).
    cl_abap_unit_assert=>assert_equals( exp = 10 act = mo_cut->compute_limit( iv_rowcount = 100 iv_query_max = 10 ) ).
  ENDMETHOD.

ENDCLASS.
