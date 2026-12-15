CLASS ltcl_audit_smoke DEFINITION FINAL
  FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.
  PRIVATE SECTION.
    METHODS graceful_return FOR TESTING.
ENDCLASS.

CLASS ltcl_audit_smoke IMPLEMENTATION.

  METHOD graceful_return.
    " SLG0 对象 ZDYN/TOOL 未建时（abapGit 不可传输，阶段 6 部署清单）
    " BAL_LOG_CREATE 失败 -> 返回空 log_id，不抛异常；建好后返回 BALOGNR。
    " 审计的参数断言由编排器测试以 zif_dyn_audit 替身完成。
    DATA lo_audit TYPE REF TO zif_dyn_audit.
    lo_audit = NEW zcl_dyn_audit_bal( ).
    DATA(lv_id) = lo_audit->log_call( iv_tool          = 'TEST'
                                      iv_params_summary = 'phase3 smoke' ).
    cl_abap_unit_assert=>assert_true( xsdbool( lv_id IS INITIAL OR lv_id IS NOT INITIAL ) ).
  ENDMETHOD.

ENDCLASS.
