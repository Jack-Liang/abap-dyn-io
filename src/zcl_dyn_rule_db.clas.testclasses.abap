CLASS ltcl_rule_matching DEFINITION FINAL
  FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS
  FRIENDS zcl_dyn_rule_db.
  PRIVATE SECTION.
    " 私有类型 ty_rules 经朋友关系直取：内存表驱动 match_rules，零 DDIC
    TYPES tt_rules TYPE STANDARD TABLE OF zcl_dyn_rule_db=>ty_rule WITH DEFAULT KEY.

    METHODS exact_allow FOR TESTING.
    METHODS wildcard_allow FOR TESTING.
    METHODS deny_wins_over_allow FOR TESTING.
    METHODS no_allow_rows_denies_all FOR TESTING.
    METHODS self_query_rejected FOR TESTING.
    METHODS self_write_rejected FOR TESTING.
ENDCLASS.

CLASS ltcl_rule_matching IMPLEMENTATION.

  METHOD exact_allow.
    " 精确表名白名单命中
    DATA lt_rules TYPE tt_rules.
    APPEND VALUE #( tabname = 'SFLIGHT' query_allow = 'X' ) TO lt_rules.
    DATA lo_cut TYPE REF TO zcl_dyn_rule_db.
    lo_cut = NEW #( ).
    DATA lv_no TYPE symsgno.
    DATA(lv_ok) = lo_cut->match_rules( EXPORTING iv_table = 'sflight'   " 大小写归一
                                                 it_rules = lt_rules
                                       IMPORTING ev_no    = lv_no ).
    cl_abap_unit_assert=>assert_true( lv_ok ).
    cl_abap_unit_assert=>assert_equals( exp = '000' act = lv_no ).
  ENDMETHOD.

  METHOD wildcard_allow.
    " CP 通配：PA* 命中 PA0001，但不命中 SFLIGHT
    DATA lt_rules TYPE tt_rules.
    APPEND VALUE #( tabname = 'PA*' query_allow = 'X' ) TO lt_rules.
    DATA lo_cut TYPE REF TO zcl_dyn_rule_db.
    lo_cut = NEW #( ).
    DATA lv_no TYPE symsgno.
    DATA(lv_ok) = lo_cut->match_rules( EXPORTING iv_table = 'PA0001'
                                                 it_rules = lt_rules
                                       IMPORTING ev_no    = lv_no ).
    cl_abap_unit_assert=>assert_true( lv_ok ).

    lv_ok = lo_cut->match_rules( EXPORTING iv_table = 'SFLIGHT'
                                           it_rules = lt_rules
                                 IMPORTING ev_no    = lv_no ).
    cl_abap_unit_assert=>assert_false( lv_ok ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_q_not_whitelisted
                                        act = lv_no ).
  ENDMETHOD.

  METHOD deny_wins_over_allow.
    " 黑名单优先于白名单：PA0008 在 PA* 白名单内仍被单独禁掉
    DATA lt_rules TYPE tt_rules.
    APPEND VALUE #( tabname = 'PA*' query_allow = 'X' ) TO lt_rules.
    APPEND VALUE #( tabname = 'PA0008' query_deny = 'X' ) TO lt_rules.
    DATA lo_cut TYPE REF TO zcl_dyn_rule_db.
    lo_cut = NEW #( ).
    DATA lv_no TYPE symsgno.
    DATA(lv_ok) = lo_cut->match_rules( EXPORTING iv_table = 'PA0008'
                                                 it_rules = lt_rules
                                       IMPORTING ev_no    = lv_no ).
    cl_abap_unit_assert=>assert_false( lv_ok ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_q_blacklisted
                                        act = lv_no ).

    " 同族其它表不受影响
    lv_ok = lo_cut->match_rules( EXPORTING iv_table = 'PA0001'
                                           it_rules = lt_rules
                                 IMPORTING ev_no    = lv_no ).
    cl_abap_unit_assert=>assert_true( lv_ok ).
  ENDMETHOD.

  METHOD no_allow_rows_denies_all.
    " 清空 = 关闸：只有黑名单行/全关时，一律拒绝（无代码内默认放行）
    DATA lt_rules TYPE tt_rules.
    APPEND VALUE #( tabname = 'SFLIGHT' query_deny = 'X' ) TO lt_rules.
    DATA lo_cut TYPE REF TO zcl_dyn_rule_db.
    lo_cut = NEW #( ).
    DATA lv_no TYPE symsgno.
    DATA(lv_ok) = lo_cut->match_rules( EXPORTING iv_table = 'ZOTHER'
                                                 it_rules = lt_rules
                                       IMPORTING ev_no    = lv_no ).
    cl_abap_unit_assert=>assert_false( lv_ok ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_q_not_whitelisted
                                        act = lv_no ).
  ENDMETHOD.

  METHOD self_query_rejected.
    " 自引用硬拒绝：查规则表自身 -> 610，优先于任何规则行
    DATA lt_rules TYPE tt_rules.
    APPEND VALUE #( tabname = '*' query_allow = 'X' ) TO lt_rules.
    DATA lo_cut TYPE REF TO zcl_dyn_rule_db.
    lo_cut = NEW #( ).
    DATA lv_no TYPE symsgno.
    DATA(lv_ok) = lo_cut->match_rules( EXPORTING iv_table = 'ZDYN_TAB_RULES'
                                                 it_rules = lt_rules
                                       IMPORTING ev_no    = lv_no ).
    cl_abap_unit_assert=>assert_false( lv_ok ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_q_rules_self_query
                                        act = lv_no ).
  ENDMETHOD.

  METHOD self_write_rejected.
    " 自引用硬拒绝：写规则表自身 -> 537，rs_rule 不填
    DATA lo_cut TYPE REF TO zcl_dyn_rule_db.
    lo_cut = NEW #( ).
    DATA lo_rules TYPE REF TO zif_dyn_rule_source.
    lo_rules = lo_cut.
    DATA lv_no TYPE symsgno.
    DATA ls_rule TYPE zif_dyn_rule_source=>ty_write_rule.
    ls_rule = lo_rules->get_write_rule( EXPORTING iv_table = 'ZDYN_TAB_RULES'
                                        IMPORTING ev_no    = lv_no ).
    cl_abap_unit_assert=>assert_equals( exp = zif_dyn_msg_no=>c_no_rules_self_write
                                        act = lv_no ).
    cl_abap_unit_assert=>assert_false( ls_rule-exist ).
    cl_abap_unit_assert=>assert_false( ls_rule-write_allow ).
  ENDMETHOD.
ENDCLASS.
