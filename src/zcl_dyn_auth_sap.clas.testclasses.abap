CLASS ltcl_auth_smoke DEFINITION FINAL
  FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.
  PRIVATE SECTION.
    METHODS callable_and_boolean FOR TESTING.
ENDCLASS.

CLASS ltcl_auth_smoke IMPLEMENTATION.

  METHOD callable_and_boolean.
    " AUTHORITY-CHECK 无法替身：本测试只保证三方法可调用且返回布尔，
    " 授权正确性在阶段 8 用 STAUTHTRACE 实测（DEV_ENVIRONMENT §5）
    DATA lo_auth TYPE REF TO zif_dyn_authority.
    lo_auth = NEW zcl_dyn_auth_sap( ).

    " DD02L-AUTHCLASS 是 NUMC(2)：测试传 '00'（字母字面量过不了 816 严格检查）
    DATA(lv_write) = lo_auth->check_tabu_write( '00' ).
    DATA(lv_read)  = lo_auth->check_tabu_read( '00' ).
    DATA(lv_dev)   = lo_auth->check_s_develop( ).

    cl_abap_unit_assert=>assert_true( xsdbool( lv_write = abap_true OR lv_write = abap_false ) ).
    cl_abap_unit_assert=>assert_true( xsdbool( lv_read = abap_true OR lv_read = abap_false ) ).
    cl_abap_unit_assert=>assert_true( xsdbool( lv_dev = abap_true OR lv_dev = abap_false ) ).
  ENDMETHOD.

ENDCLASS.
