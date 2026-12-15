* 授权替身：可切换通过/拒绝（AUTHORITY-CHECK 不可替身，走接口注入）
CLASS lcl_rauth_stub DEFINITION FINAL CREATE PUBLIC.
  PUBLIC SECTION.
    INTERFACES zif_dyn_authority.
    DATA mv_ok TYPE abap_bool.
ENDCLASS.

CLASS lcl_rauth_stub IMPLEMENTATION.
  METHOD zif_dyn_authority~check_tabu_write.
    CLEAR rv_ok.
  ENDMETHOD.
  METHOD zif_dyn_authority~check_tabu_read.
    CLEAR rv_ok.
  ENDMETHOD.
  METHOD zif_dyn_authority~check_s_develop.
    rv_ok = mv_ok.
  ENDMETHOD.
ENDCLASS.

CLASS lcl_raudit_stub DEFINITION FINAL CREATE PUBLIC.
  PUBLIC SECTION.
    INTERFACES zif_dyn_audit.
    DATA mv_called TYPE i.
ENDCLASS.

CLASS lcl_raudit_stub IMPLEMENTATION.
  METHOD zif_dyn_audit~log_call.
    mv_called = mv_called + 1.
    rv_log_id = 'TESTLOG'.
  ENDMETHOD.
ENDCLASS.

CLASS ltcl_run_flow DEFINITION FINAL
  FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.
  PRIVATE SECTION.
    DATA mo_auth TYPE REF TO lcl_rauth_stub.
    DATA mo_audit TYPE REF TO lcl_raudit_stub.
    DATA mo_cut TYPE REF TO zcl_dyn_abap_run.

    METHODS setup.
    METHODS t_source_empty FOR TESTING.
    METHODS t_runmode_invalid FOR TESTING.
    METHODS t_no_auth FOR TESTING.
    METHODS t_wrapper_rejected FOR TESTING.
    METHODS t_too_long FOR TESTING.
    METHODS t_chk_ok FOR TESTING.
    METHODS t_chk_syntax_error FOR TESTING.
    METHODS t_gen_ok FOR TESTING.
    METHODS t_run_ok FOR TESTING.
    METHODS t_run_runtime_error FOR TESTING.
    METHODS t_run_subrc_leak FOR TESTING.
    METHODS t_audit_called FOR TESTING.
ENDCLASS.

CLASS ltcl_run_flow IMPLEMENTATION.

  METHOD setup.
    mo_auth = NEW lcl_rauth_stub( ).
    mo_audit = NEW lcl_raudit_stub( ).
    mo_auth->mv_ok = abap_true.
    mo_cut = zcl_dyn_abap_run=>create( io_auth = mo_auth io_audit = mo_audit ).
  ENDMETHOD.

  METHOD t_source_empty.
    DATA ls_res TYPE zdyn_s_result.
    mo_cut->run( EXPORTING iv_source = `` IMPORTING es_result = ls_res ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_r_source_empty act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_runmode_invalid.
    " 非法模式显式拒绝（712），不再像 v1 那样静默回落 RUN
    DATA ls_res TYPE zdyn_s_result.
    mo_cut->run( EXPORTING iv_source = `cv_out = 'x'.` iv_runmode = 'XXX'
                 IMPORTING es_result = ls_res ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_r_runmode_invalid act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_no_auth.
    mo_auth->mv_ok = abap_false.
    DATA ls_res TYPE zdyn_s_result.
    mo_cut->run( EXPORTING iv_source = `cv_out = 'x'.` IMPORTING es_result = ls_res ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_r_s_develop_missing act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_wrapper_rejected.
    " 首个非空行以 FORM 开头 -> 702（会生成嵌套包装）
    DATA ls_res TYPE zdyn_s_result.
    mo_cut->run( EXPORTING iv_source = |FORM foo.\ncv_out = 'x'.| IMPORTING es_result = ls_res ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_r_wrapper_rejected act = ls_res-msg_no ).
  ENDMETHOD.

  METHOD t_too_long.
    " 行数超限：maxline=1，两行 -> 704，count 已带调用方行数
    DATA ls_res TYPE zdyn_s_result.
    mo_cut->run( EXPORTING iv_source = |cv_out = '1'.\ncv_out = '2'.|
                           iv_maxline = 1
                 IMPORTING es_result = ls_res ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_r_too_long act = ls_res-msg_no ).
    cl_abap_unit_assert=>assert_equals( exp = 2 act = ls_res-count ).
  ENDMETHOD.

  METHOD t_chk_ok.
    " CHK 三态之一：语法通过 -> 706，无临时池名
    DATA ls_res TYPE zdyn_s_result.
    DATA lv_prog TYPE progname.
    mo_cut->run( EXPORTING iv_source = `cv_out = 'x'.` iv_runmode = 'CHK'
                 IMPORTING es_result = ls_res ev_prog = lv_prog ).
    cl_abap_unit_assert=>assert_true( ls_res-success ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_r_check_passed act = ls_res-msg_no ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = ls_res-count ).
    cl_abap_unit_assert=>assert_initial( lv_prog ).
  ENDMETHOD.

  METHOD t_chk_syntax_error.
    " CHK 语法错：行号换算回调用方行号（错误在第 2 行）
    DATA ls_res TYPE zdyn_s_result.
    mo_cut->run( EXPORTING iv_source = |cv_out = 'a'.\nlv_n = lv_n + .| iv_runmode = 'CHK'
                 IMPORTING es_result = ls_res ).
    cl_abap_unit_assert=>assert_false( ls_res-success ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_r_syntax_error act = ls_res-msg_no ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls_res-message CS 'at source line 2' ) ).
  ENDMETHOD.

  METHOD t_gen_ok.
    " GEN 三态之一：生成不执行 -> 708，临时池名回传，ev_out 为空
    DATA ls_res TYPE zdyn_s_result.
    DATA lv_prog TYPE progname.
    DATA lv_out TYPE string.
    mo_cut->run( EXPORTING iv_source = `cv_out = 'x'.` iv_runmode = 'GEN'
                 IMPORTING es_result = ls_res ev_prog = lv_prog ev_out = lv_out ).
    cl_abap_unit_assert=>assert_true( ls_res-success ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_r_compiled act = ls_res-msg_no ).
    cl_abap_unit_assert=>assert_not_initial( lv_prog ).
    cl_abap_unit_assert=>assert_initial( lv_out ).
  ENDMETHOD.

  METHOD t_run_ok.
    " RUN 全流程：生成 + 执行，cv_out 带回
    DATA ls_res TYPE zdyn_s_result.
    DATA lv_prog TYPE progname.
    DATA lv_out TYPE string.
    mo_cut->run( EXPORTING iv_source = `cv_out = 'it works'.`
                 IMPORTING es_result = ls_res ev_prog = lv_prog ev_out = lv_out ).
    cl_abap_unit_assert=>assert_true( ls_res-success ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_r_executed act = ls_res-msg_no ).
    cl_abap_unit_assert=>assert_equals( exp = 'it works' act = lv_out ).
    cl_abap_unit_assert=>assert_not_initial( lv_prog ).
  ENDMETHOD.

  METHOD t_run_runtime_error.
    " 运行期类异常 -> 710；ev_out 保留出错前已赋的值
    DATA ls_res TYPE zdyn_s_result.
    DATA lv_out TYPE string.
    mo_cut->run( EXPORTING iv_source = |cv_out = 'partial'.\nDATA lv_i TYPE i.\nlv_i = 1 / 0.|
                 IMPORTING es_result = ls_res ev_out = lv_out ).
    cl_abap_unit_assert=>assert_false( ls_res-success ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_r_runtime_error act = ls_res-msg_no ).
    cl_abap_unit_assert=>assert_equals( exp = 'partial' act = lv_out ).
  ENDMETHOD.

  METHOD t_run_subrc_leak.
    " 回归（2026-12-15）：PERFORM IF FOUND 不重置 sy-subrc，用户最后一条语句
    " 留下 subrc<>0（空表 LOOP AT）曾泄漏成假 710 池丢失——包装已强制归零
    DATA ls_res TYPE zdyn_s_result.
    DATA lv_out TYPE string.
    DATA lv_src TYPE string.
    lv_src = |DATA lt_e TYPE string_table.\n| &&
             |LOOP AT lt_e INTO DATA(lv_x). ENDLOOP.\n| &&
             |cv_out = 'leak-fixed'.|.
    mo_cut->run( EXPORTING iv_source = lv_src
                 IMPORTING es_result = ls_res ev_out = lv_out ).
    cl_abap_unit_assert=>assert_true( act = ls_res-success
                                     msg = |msg_no={ ls_res-msg_no }; { ls_res-message }| ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_r_executed act = ls_res-msg_no ).
    cl_abap_unit_assert=>assert_equals( exp = 'leak-fixed' act = lv_out ).
  ENDMETHOD.

  METHOD t_audit_called.
    DATA ls_res TYPE zdyn_s_result.
    mo_cut->run( EXPORTING iv_source = `cv_out = 'x'.` IMPORTING es_result = ls_res ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = mo_audit->mv_called ).
    cl_abap_unit_assert=>assert_equals( exp = 'TESTLOG' act = ls_res-log_id ).
  ENDMETHOD.

ENDCLASS.
