CLASS ltcl_abap_runner DEFINITION FINAL
  FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.
  PRIVATE SECTION.
    DATA mo_r TYPE REF TO zcl_abap_runner.
    METHODS setup.
    METHODS run_empty_source FOR TESTING.
    METHODS run_rejects_wrapper FOR TESTING.
    METHODS run_syntax_check_ok FOR TESTING.
    METHODS run_syntax_check_error FOR TESTING.
    METHODS run_maxline_guard FOR TESTING.
    METHODS run_generate_only FOR TESTING.
    METHODS run_exec_returns_out FOR TESTING.
ENDCLASS.

CLASS ltcl_abap_runner IMPLEMENTATION.
  METHOD setup.
    mo_r = NEW zcl_abap_runner( ).
  ENDMETHOD.
  METHOD run_empty_source.
    DATA(ls) = mo_r->run( iv_source = `` iv_test = 'C' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'IV_SOURCE is empty' ) ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CP 'E:*' ) ).
  ENDMETHOD.
  METHOD run_rejects_wrapper.
    " FORM/PROGRAM/FORM 包装语句在 run() 内部被 check_wrapper 拒绝
    DATA(ls) = mo_r->run( iv_source = 'FORM foo.' iv_test = 'C' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'statements only' ) ).
  ENDMETHOD.
  METHOD run_syntax_check_ok.
    DATA(ls) = mo_r->run( iv_source = `cv_out = 'x'.` iv_test = 'C' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'syntax check passed' ) ).
  ENDMETHOD.
  METHOD run_syntax_check_error.
    DATA(ls) = mo_r->run( iv_source = |lv_n = lv_n + .| iv_test = 'C' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'syntax error' ) ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'at source line 1' ) ).
  ENDMETHOD.
  METHOD run_maxline_guard.
    " 用字符串模板：模板里的 \n 是真换行；反引号字面量里的 \n 只是两个字符
    DATA(ls) = mo_r->run( iv_source = |cv_out = 1.\ncv_out = 2.| iv_maxline = 1 iv_test = 'C' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'source too long' ) ).
  ENDMETHOD.
  METHOD run_generate_only.
    DATA(ls) = mo_r->run( iv_source = `cv_out = 'a'.` iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'compiled' ) ).
    cl_abap_unit_assert=>assert_not_initial( ls-prog ).
    cl_abap_unit_assert=>assert_initial( ls-out ).
  ENDMETHOD.
  METHOD run_exec_returns_out.
    DATA(ls) = mo_r->run( iv_source = `cv_out = 'it works'.` iv_test = ' ' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'executed' ) ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CP 'OK:*' ) ).
    cl_abap_unit_assert=>assert_equals( exp = 'it works' act = ls-out ).
  ENDMETHOD.
ENDCLASS.
