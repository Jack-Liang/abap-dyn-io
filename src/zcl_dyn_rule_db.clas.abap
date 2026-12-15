CLASS zcl_dyn_rule_db DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
*----------------------------------------------------------------------*
* ZIF_DYN_RULE_SOURCE 的 SAP 实现：SELECT ZDYN_TAB_RULES + 匹配逻辑。
*   get_write_rule     : 规则表原始行（exist / write_allow / max_row /
*                        valid_until），505-507 的解释归写编排器。
*                        自引用硬拒绝：ZDYN_TAB_RULES 自身 -> ev_no=537。
*   check_query_allowed: 查侧准入一步完成 —— 先黑名单（QUERY_DENY='X'，
*                        优先）后白名单（QUERY_ALLOW='X'），TABNAME 支持
*                        CP 通配（如 PA*）；没有启用的白名单行时全部拒绝
*                        （清空 = 关闸）；自引用 -> 610。
*   get_query_max      : 精确键行的 QUERY_MAX_ROW（>0 才生效；通配行不
*                        参与上限计算，默认 100000 由编排器兜底）
* 匹配逻辑（match_rules）是纯函数：本地测试类以内存表直驱，零 DDIC 依赖
* （测试矩阵：RULE_DB | 内存表 stub 测匹配逻辑 | CP 通配、deny 优先、
* 自引用排除）。
*----------------------------------------------------------------------*
    INTERFACES zif_dyn_rule_source.

    " 与 ZDYN_TAB_RULES 行结构对应的本地镜像 + 纯匹配函数：
    " 公开以便测试类直驱（abaplint check_syntax 不建模友元），
    " 编排器仍只走 ZIF_DYN_RULE_SOURCE
    TYPES: BEGIN OF ty_rule,
             tabname       TYPE zdyn_tab_rules-tabname,
             write_allow   TYPE zdyn_tab_rules-write_allow,
             query_allow   TYPE zdyn_tab_rules-query_allow,
             query_deny    TYPE zdyn_tab_rules-query_deny,
             max_row       TYPE zdyn_tab_rules-max_row,
             query_max_row TYPE zdyn_tab_rules-query_max_row,
             valid_until   TYPE zdyn_tab_rules-valid_until,
           END OF ty_rule.
    TYPES tt_rules TYPE STANDARD TABLE OF ty_rule WITH DEFAULT KEY.

    METHODS match_rules
      IMPORTING iv_table          TYPE tabname
                it_rules          TYPE tt_rules
      EXPORTING ev_no             TYPE symsgno
                es_allow          TYPE ty_rule
      RETURNING VALUE(rv_allowed) TYPE abap_bool.

  PRIVATE SECTION.
    CONSTANTS c_rules_tab TYPE tabname VALUE 'ZDYN_TAB_RULES'.

    METHODS load_rules
      RETURNING VALUE(rt_rules) TYPE tt_rules.
ENDCLASS.



CLASS zcl_dyn_rule_db IMPLEMENTATION.


  METHOD zif_dyn_rule_source~get_write_rule.
    CLEAR ev_no.
    DATA lv_table TYPE tabname.
    lv_table = to_upper( iv_table ).
    IF lv_table = c_rules_tab.
      " 自引用硬拒绝（537）：规则表不可经本工具改写，编排器短路
      ev_no = zif_dyn_msg_no=>c_no_rules_self_write.
      RETURN.
    ENDIF.
    SELECT SINGLE write_allow, max_row, valid_until
      FROM zdyn_tab_rules
      INTO ( @rs_rule-write_allow, @rs_rule-max_row, @rs_rule-valid_until )
      WHERE tabname = @lv_table.
    IF sy-subrc = 0.
      rs_rule-exist       = abap_true.
      rs_rule-write_allow = xsdbool( rs_rule-write_allow = 'X' ).
    ENDIF.
  ENDMETHOD.


  METHOD zif_dyn_rule_source~check_query_allowed.
    DATA lt_rules TYPE tt_rules.
    lt_rules = load_rules( ).
    rv_allowed = match_rules( EXPORTING iv_table = iv_table
                                        it_rules = lt_rules
                              IMPORTING ev_no    = ev_no ).
  ENDMETHOD.


  METHOD zif_dyn_rule_source~get_query_max.
    " 精确键行才参与上限（QUERY_MAX_ROW 只降不升；0/无行 = 编排器默认值）
    SELECT SINGLE query_max_row
      FROM zdyn_tab_rules
      INTO @rv_max
      WHERE tabname = @iv_table.
    IF sy-subrc <> 0.
      CLEAR rv_max.
    ENDIF.
  ENDMETHOD.


  METHOD load_rules.
    SELECT tabname, write_allow, query_allow, query_deny,
           max_row, query_max_row, valid_until
      FROM zdyn_tab_rules
      INTO CORRESPONDING FIELDS OF TABLE @rt_rules.
  ENDMETHOD.


  METHOD match_rules.
    CLEAR: ev_no, es_allow.
    rv_allowed = abap_false.
    DATA lv_table TYPE tabname.
    lv_table = to_upper( iv_table ).

    " 自引用硬拒绝（610）：规则表不可经本工具查询
    IF lv_table = c_rules_tab.
      ev_no = zif_dyn_msg_no=>c_no_q_rules_self_query.
      RETURN.
    ENDIF.

    " 黑名单优先：任一 QUERY_DENY 行（含通配）命中即拒绝
    LOOP AT it_rules ASSIGNING FIELD-SYMBOL(<deny>) WHERE query_deny = 'X'.
      IF lv_table CP to_upper( <deny>-tabname ).
        ev_no = zif_dyn_msg_no=>c_no_q_blacklisted.
        RETURN.
      ENDIF.
    ENDLOOP.

    " 白名单：任一 QUERY_ALLOW 行（含通配）命中即放行；
    " 一条都没有（或全关）时拒绝 —— 清空 = 关闸，无代码内默认放行
    LOOP AT it_rules ASSIGNING FIELD-SYMBOL(<allow>) WHERE query_allow = 'X'.
      IF lv_table CP to_upper( <allow>-tabname ).
        ev_no = '000'.
        es_allow = <allow>.
        rv_allowed = abap_true.
        RETURN.
      ENDIF.
    ENDLOOP.
    ev_no = zif_dyn_msg_no=>c_no_q_not_whitelisted.
  ENDMETHOD.
ENDCLASS.
