* ===== 测试替身：五个依赖全替身，零 DDIC 依赖（DoD） ==================
CLASS lcl_rows_stub DEFINITION FINAL CREATE PUBLIC.
  PUBLIC SECTION.
    INTERFACES zif_dyn_row_source.
    DATA mv_error TYPE string.
    DATA mt_rows TYPE zif_dyn_row_source=>tt_rows.
ENDCLASS.

CLASS lcl_rows_stub IMPLEMENTATION.
  METHOD zif_dyn_row_source~parse.
    rs_result-error = mv_error.
    rs_result-rows = mt_rows.
  ENDMETHOD.
ENDCLASS.

CLASS lcl_wmeta_stub DEFINITION FINAL CREATE PUBLIC.
  PUBLIC SECTION.
    INTERFACES zif_dyn_table_meta.
    DATA mv_exists TYPE abap_bool.
    DATA mv_tabclass TYPE dd02l-tabclass.
    DATA mv_authgrp TYPE dd02l-authclass.
    DATA mv_clidep TYPE dd02l-clidep.
    DATA mt_keys TYPE zif_dyn_table_meta=>tt_key_fields.
    DATA mo_struct TYPE REF TO cl_abap_structdescr.
ENDCLASS.

CLASS lcl_wmeta_stub IMPLEMENTATION.
  METHOD zif_dyn_table_meta~get_table_meta.
    rs_meta-exists = mv_exists.
    rs_meta-tabclass = mv_tabclass.
    rs_meta-authgrp = mv_authgrp.
    rs_meta-clidep = mv_clidep.
  ENDMETHOD.
  METHOD zif_dyn_table_meta~get_key_fields.
    rt_keys = mt_keys.
  ENDMETHOD.
  METHOD zif_dyn_table_meta~get_struct_descr.
    CLEAR ev_error.
    IF mo_struct IS NOT BOUND.
      mo_struct = cl_abap_structdescr=>create(
        VALUE #( ( name = 'MANDT'  type = cl_abap_elemdescr=>get_c( 3 ) )
                 ( name = 'F_CHAR' type = cl_abap_elemdescr=>get_c( 10 ) )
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

CLASS lcl_wrules_stub DEFINITION FINAL CREATE PUBLIC.
  PUBLIC SECTION.
    INTERFACES zif_dyn_rule_source.
    DATA mv_exist TYPE abap_bool.
    DATA mv_allow TYPE abap_bool.
    DATA mv_valid_until TYPE d.
    DATA mv_max_row TYPE i.
    DATA mv_self_deny TYPE abap_bool.
ENDCLASS.

CLASS lcl_wrules_stub IMPLEMENTATION.
  METHOD zif_dyn_rule_source~get_write_rule.
    CLEAR ev_no.
    IF mv_self_deny = abap_true.
      ev_no = zif_dyn_msg_no=>c_no_rules_self_write.
      RETURN.
    ENDIF.
    rs_rule-exist = mv_exist.
    rs_rule-write_allow = mv_allow.
    rs_rule-valid_until = mv_valid_until.
    rs_rule-max_row = mv_max_row.
  ENDMETHOD.
  METHOD zif_dyn_rule_source~check_query_allowed.
    CLEAR ev_no.
  ENDMETHOD.
  METHOD zif_dyn_rule_source~get_query_max.
    CLEAR rv_max.
  ENDMETHOD.
ENDCLASS.

CLASS lcl_wauth_stub DEFINITION FINAL CREATE PUBLIC.
  PUBLIC SECTION.
    INTERFACES zif_dyn_authority.
    DATA mv_ok TYPE abap_bool.
ENDCLASS.

CLASS lcl_wauth_stub IMPLEMENTATION.
  METHOD zif_dyn_authority~check_tabu_write.
    rv_ok = mv_ok.
  ENDMETHOD.
  METHOD zif_dyn_authority~check_tabu_read.
    rv_ok = mv_ok.
  ENDMETHOD.
  METHOD zif_dyn_authority~check_s_develop.
    rv_ok = mv_ok.
  ENDMETHOD.
ENDCLASS.

CLASS lcl_waudit_stub DEFINITION FINAL CREATE PUBLIC.
  PUBLIC SECTION.
    INTERFACES zif_dyn_audit.
    DATA mv_called TYPE i.
ENDCLASS.

CLASS lcl_waudit_stub IMPLEMENTATION.
  METHOD zif_dyn_audit~log_call.
    mv_called = mv_called + 1.
    rv_log_id = 'TESTLOG'.
  ENDMETHOD.
ENDCLASS.

* ===== 用例 ==========================================================
CLASS ltcl_write_flow DEFINITION FINAL
  FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.
  PRIVATE SECTION.
    DATA mo_rows TYPE REF TO lcl_rows_stub.
    DATA mo_meta TYPE REF TO lcl_wmeta_stub.
    DATA mo_rules TYPE REF TO lcl_wrules_stub.
    DATA mo_auth TYPE REF TO lcl_wauth_stub.
    DATA mo_audit TYPE REF TO lcl_waudit_stub.
    DATA mo_cut TYPE REF TO zcl_dyn_table_write.

    METHODS setup.
    " 各失败路径（信封断言按 msg_no，阶段 7 断言改造的前置形态）
    METHODS t_table_empty FOR TESTING.
    METHODS t_mode_invalid FOR TESTING.
    METHODS t_data_empty FOR TESTING.
    METHODS t_table_missing FOR TESTING.
    METHODS t_not_transp FOR TESTING.
    METHODS t_rule_missing FOR TESTING.
    METHODS t_rule_off FOR TESTING.
    METHODS t_rule_expired FOR TESTING.
    METHODS t_self_write FOR TESTING.
    METHODS t_no_auth FOR TESTING.
    METHODS t_row_limit FOR TESTING.
    METHODS t_parse_error FOR TESTING.
    METHODS t_cross_client FOR TESTING.
    METHODS t_key_empty FOR TESTING.
    METHODS t_dryrun_ok FOR TESTING.
    METHODS t_audit_called FOR TESTING.
    METHODS t_empty_array FOR TESTING.
    METHODS t_byte_limit FOR TESTING.
ENDCLASS.

CLASS ltcl_write_flow IMPLEMENTATION.

  METHOD setup.
    mo_rows = NEW lcl_rows_stub( ).
    mo_meta = NEW lcl_wmeta_stub( ).
    mo_rules = NEW lcl_wrules_stub( ).
    mo_auth = NEW lcl_wauth_stub( ).
    mo_audit = NEW lcl_waudit_stub( ).
    " 缺省全绿基线：表存在且 TRANSP、规则放行、有授权
    mo_meta->mv_exists = abap_true.
    mo_meta->mv_tabclass = 'TRANSP'.
    mo_meta->mv_authgrp = '00'.
    mo_meta->mv_clidep = 'X'.
    APPEND VALUE #( fieldname = 'F_CHAR' datatype = 'CHAR' ) TO mo_meta->mt_keys.
    APPEND VALUE #( fieldname = 'MANDT' datatype = 'CLNT' ) TO mo_meta->mt_keys.
    mo_rules->mv_exist = abap_true.
    mo_rules->mv_allow = abap_true.
    mo_auth->mv_ok = abap_true.
    mo_rows->mt_rows = VALUE #( ( pairs = VALUE #( ( name = 'F_CHAR' value = 'a' )
                                                   ( name = 'MANDT' value = sy-mandt ) ) ) ).
    mo_cut = zcl_dyn_table_write=>create( io_row_source = mo_rows
                                          io_meta       = mo_meta
                                          io_rules      = mo_rules
                                          io_auth       = mo_auth
                                          io_audit      = mo_audit ).
  ENDMETHOD.

  METHOD t_table_empty.
    DATA ls_res TYPE zdyn_s_result.
    DATA lt_err TYPE zdyn_t_row_error.
    mo_cut->write( EXPORTING iv_table = '' iv_data = `[{"F_CHAR":"a"}]`
                   IMPORTING es_result = ls_res et_errors = lt_err ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_table_empty act = ls_res-msg_no ).
    cl_abap_unit_assert=>assert_false( ls_res-success ).
  ENDMETHOD.

  METHOD t_mode_invalid.
    DATA ls_res TYPE zdyn_s_result.
    DATA lt_err TYPE zdyn_t_row_error.
    mo_cut->write( EXPORTING iv_table = 'ZT' iv_mode = 'X' iv_data = `[]`
                   IMPORTING es_result = ls_res et_errors = lt_err ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_mode_invalid act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_data_empty.
    DATA ls_res TYPE zdyn_s_result.
    DATA lt_err TYPE zdyn_t_row_error.
    mo_cut->write( EXPORTING iv_table = 'ZT' iv_data = `` IMPORTING es_result = ls_res et_errors = lt_err ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_data_empty act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_table_missing.
    mo_meta->mv_exists = abap_false.
    DATA ls_res TYPE zdyn_s_result.
    DATA lt_err TYPE zdyn_t_row_error.
    mo_cut->write( EXPORTING iv_table = 'ZNOPE' iv_data = `[{}]`
                   IMPORTING es_result = ls_res et_errors = lt_err ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_table_missing act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_not_transp.
    " v2 红线 D7：仅 TRANSP 可写（VIEW/POOL/CLUSTER 一律拒）
    mo_meta->mv_tabclass = 'VIEW'.
    DATA ls_res TYPE zdyn_s_result.
    DATA lt_err TYPE zdyn_t_row_error.
    mo_cut->write( EXPORTING iv_table = 'ZVIEW' iv_data = `[{}]`
                   IMPORTING es_result = ls_res et_errors = lt_err ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_not_transp act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_rule_missing.
    mo_rules->mv_exist = abap_false.
    DATA ls_res TYPE zdyn_s_result.
    DATA lt_err TYPE zdyn_t_row_error.
    mo_cut->write( EXPORTING iv_table = 'ZT' iv_data = `[{}]`
                   IMPORTING es_result = ls_res et_errors = lt_err ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_rule_missing act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_rule_off.
    mo_rules->mv_allow = abap_false.
    DATA ls_res TYPE zdyn_s_result.
    DATA lt_err TYPE zdyn_t_row_error.
    mo_cut->write( EXPORTING iv_table = 'ZT' iv_data = `[{}]`
                   IMPORTING es_result = ls_res et_errors = lt_err ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_rule_off act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_rule_expired.
    mo_rules->mv_valid_until = '20200101'.
    DATA ls_res TYPE zdyn_s_result.
    DATA lt_err TYPE zdyn_t_row_error.
    mo_cut->write( EXPORTING iv_table = 'ZT' iv_data = `[{}]`
                   IMPORTING es_result = ls_res et_errors = lt_err ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_rule_expired act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_self_write.
    " 自引用硬拒绝：写规则表自身 -> 537
    mo_rules->mv_self_deny = abap_true.
    DATA ls_res TYPE zdyn_s_result.
    DATA lt_err TYPE zdyn_t_row_error.
    mo_cut->write( EXPORTING iv_table = 'ZDYN_TAB_RULES' iv_data = `[{}]`
                   IMPORTING es_result = ls_res et_errors = lt_err ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_rules_self_write act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_no_auth.
    mo_auth->mv_ok = abap_false.
    DATA ls_res TYPE zdyn_s_result.
    DATA lt_err TYPE zdyn_t_row_error.
    mo_cut->write( EXPORTING iv_table = 'ZT' iv_data = `[{}]`
                   IMPORTING es_result = ls_res et_errors = lt_err ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_tabu_write_missing act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_row_limit.
    " 规则行数上限只降不升：MAX_ROW=1，两行 -> 509
    mo_rules->mv_max_row = 1.
    mo_rows->mt_rows = VALUE #( ( pairs = VALUE #( ( name = 'F_CHAR' value = 'a' ) ) )
                                ( pairs = VALUE #( ( name = 'F_CHAR' value = 'b' ) ) ) ).
    DATA ls_res TYPE zdyn_s_result.
    DATA lt_err TYPE zdyn_t_row_error.
    mo_cut->write( EXPORTING iv_table = 'ZT' iv_data = `[{"F_CHAR":"a"},{"F_CHAR":"b"}]`
                   IMPORTING es_result = ls_res et_errors = lt_err ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_row_limit act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_parse_error.
    " 解析失败：信封 msg_no='000'，原话在 message
    mo_rows->mv_error = 'parsed: bad json'.
    DATA ls_res TYPE zdyn_s_result.
    DATA lt_err TYPE zdyn_t_row_error.
    mo_cut->write( EXPORTING iv_table = 'ZT' iv_data = `[x]`
                   IMPORTING es_result = ls_res et_errors = lt_err ).
    cl_abap_unit_assert=>assert_false( ls_res-success ).
    cl_abap_unit_assert=>assert_equals( exp = '000' act = ls_res-msg_no ).
    cl_abap_unit_assert=>assert_equals( exp = 'parsed: bad json' act = ls_res-message ).
  ENDMETHOD.

  METHOD t_cross_client.
    " 异 client -> 行错误 536 全量收集，有错全不写
    mo_rows->mt_rows = VALUE #( ( pairs = VALUE #( ( name = 'F_CHAR' value = 'a' )
                                                   ( name = 'MANDT' value = '999' ) ) ) ).
    DATA ls_res TYPE zdyn_s_result.
    DATA lt_err TYPE zdyn_t_row_error.
    mo_cut->write( EXPORTING iv_table = 'ZT' iv_data = `[{"MANDT":"999"}]` iv_dryrun = abap_true
                   IMPORTING es_result = ls_res et_errors = lt_err ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = lines( lt_err ) ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_cross_client act = lt_err[ 1 ]-msg_no ).
    cl_abap_unit_assert=>assert_false( ls_res-success ).
  ENDMETHOD.

  METHOD t_key_empty.
    " M 模式主键缺失 -> 行错误 520
    mo_rows->mt_rows = VALUE #( ( pairs = VALUE #( ( name = 'F_CHAR' value = 'a' ) ) ) ).
    " 键清单只留 MANDT（行里没给 MANDT -> 键空）
    mo_meta->mt_keys = VALUE #( ( fieldname = 'MANDT' datatype = 'CLNT' ) ).
    DATA ls_res TYPE zdyn_s_result.
    DATA lt_err TYPE zdyn_t_row_error.
    mo_cut->write( EXPORTING iv_table = 'ZT' iv_data = `[{"F_CHAR":"a"}]` iv_dryrun = abap_true
                   IMPORTING es_result = ls_res et_errors = lt_err ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = lines( lt_err ) ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_key_empty act = lt_err[ 1 ]-msg_no ).
  ENDMETHOD.

  METHOD t_dryrun_ok.
    " 全绿基线 + dryrun：531，count=行数，不触策略
    DATA ls_res TYPE zdyn_s_result.
    DATA lt_err TYPE zdyn_t_row_error.
    mo_cut->write( EXPORTING iv_table = 'ZT' iv_data = `[{"F_CHAR":"a","MANDT":"001"}]` iv_dryrun = abap_true
                   IMPORTING es_result = ls_res et_errors = lt_err ).
    cl_abap_unit_assert=>assert_initial( lt_err ).
    cl_abap_unit_assert=>assert_true( ls_res-success ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_ok_dryrun act = ls_res-msg_no ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = ls_res-count ).
  ENDMETHOD.

  METHOD t_empty_array.
    " 盲区补测：[] 语法合法但无有效行 -> 530（解析层不报，编排器报）
    mo_rows->mt_rows = VALUE #( ).
    DATA ls_res TYPE zdyn_s_result.
    DATA lt_err TYPE zdyn_t_row_error.
    mo_cut->write( EXPORTING iv_table = 'ZT' iv_data = `[]` iv_dryrun = abap_true
                   IMPORTING es_result = ls_res et_errors = lt_err ).
    cl_abap_unit_assert=>assert_false( ls_res-success ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_no_data_row act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_byte_limit.
    " 盲区补测：IV_DATA 超 10MB 字节上限 -> 535（UTF-8 字节数，常量可读）
    DATA(lv_big) = repeat( val = 'x' occ = zcl_dyn_table_write=>c_max_bytes + 1 ).
    DATA ls_res TYPE zdyn_s_result.
    DATA lt_err TYPE zdyn_t_row_error.
    mo_cut->write( EXPORTING iv_table = 'ZT' iv_data = lv_big
                   IMPORTING es_result = ls_res et_errors = lt_err ).
    cl_abap_unit_assert=>assert_false( ls_res-success ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_byte_limit act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_audit_called.
    " BAL 审计入口在准入之后被调用；log_id 回传信封
    DATA ls_res TYPE zdyn_s_result.
    DATA lt_err TYPE zdyn_t_row_error.
    mo_cut->write( EXPORTING iv_table = 'ZT' iv_data = `[{"F_CHAR":"a"}]` iv_dryrun = abap_true
                   IMPORTING es_result = ls_res et_errors = lt_err ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = mo_audit->mv_called ).
    cl_abap_unit_assert=>assert_equals( exp = 'TESTLOG' act = ls_res-log_id ).
  ENDMETHOD.

ENDCLASS.
