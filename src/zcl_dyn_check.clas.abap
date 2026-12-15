CLASS zcl_dyn_check DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
*----------------------------------------------------------------------*
* 部署自检（v2）：新系统部署后一次调用，返回逐项检查报告（FM 薄壳
* ZFM_DYN_CHECK 调 run_full 出信封 + JSON）。
*   01 FM RFC 使能（TFDIR-FMODE=R，三入口）
*   02 编排器类激活态（REPOSRC R3STATE=A 的类池）
*   03 ZDYN_MSG 号段齐全（T100 EN 计数 = c_exp_msg_total）
*   04 规则表播种覆盖面（当前 client：total / WRITE_ALLOW / QUERY_ALLOW）
*   05 SLG0 日志对象 ZDYN/TOOL 已建（BALOBJ/BALSUB——不建则审计静默降级）
*   06 检查点组 ZDYN_CONTROL 存在 + LOG-POINT 当前开关态（AAB_ID_ACT）
*   07 授权自检（当前 RFC 用户：S_RFC 03 + S_DEVELOP，口径同
*      ZCL_DYN_AUTH_SAP；S_TABU_DIS 按目标表授权组，漏授时报 508/609）
*   08 client 提示（ZFM_DYN_ABAP_RUN 仅 dev/test client 的策略提醒）
* 每项独立 TRY/CATCH：单项内部错误 → status=F 带原文，不影响其余项。
* 纯逻辑助手公开可测（先例 RULE_DB match_rules）；DB 读取路径由本 FM
* 的部署自举冒烟覆盖（新系统上第一次调用 = 冒烟本身）。
*----------------------------------------------------------------------*
    TYPES: BEGIN OF ty_check,
             check  TYPE char40,
             status TYPE char1,
             detail TYPE string,
           END OF ty_check,
           tt_check TYPE STANDARD TABLE OF ty_check WITH DEFAULT KEY.

    CONSTANTS: c_st_ok    TYPE char1 VALUE 'O',
               c_st_warn  TYPE char1 VALUE 'W',
               c_st_fail  TYPE char1 VALUE 'F'.

    " T100（EN）预期总数：writer 500-540 共 41 + query 600-612 共 13
    " + runner 700-712 共 13 + check 811 共 1 = 68
    CONSTANTS c_exp_msg_total TYPE i VALUE 68.

    CLASS-METHODS run
      RETURNING VALUE(rt_checks) TYPE tt_check.

    " 信封 + JSON 一次性出口（FM 薄壳调这里）
    CLASS-METHODS run_full
      EXPORTING es_result TYPE zdyn_s_result
                ev_data   TYPE string.

    " 纯逻辑助手（公开可测，先例 RULE_DB match_rules）
    CLASS-METHODS eval_rules
      IMPORTING iv_total  TYPE i
                iv_write  TYPE i
                iv_query  TYPE i
      EXPORTING ev_status TYPE char1
                ev_detail TYPE string.

    CLASS-METHODS eval_msg_count
      IMPORTING iv_count  TYPE i
      EXPORTING ev_status TYPE char1
                ev_detail TYPE string.
ENDCLASS.



CLASS zcl_dyn_check IMPLEMENTATION.

  METHOD run.
    DATA ls_c     TYPE ty_check.
    DATA lv_n     TYPE string.
    DATA lv_cnt   TYPE i.
    DATA lv_cnt2  TYPE i.
    DATA lv_bad   TYPE i.
    DATA lv_fmode TYPE c LENGTH 1.
    DATA lv_rc    TYPE i.
    DATA lv_cp    TYPE progname.
    DATA lv_total TYPE i.
    DATA lv_w     TYPE i.
    DATA lv_q     TYPE i.
    DATA lt_names TYPE string_table.

    " ---- 01 FM RFC 使能 ------------------------------------------------
    TRY.
        CLEAR ls_c.
        ls_c-check = '01 FM RFC-enabled'.
        lt_names = VALUE #( ( `ZFM_DYN_TABLE_WRITE` )
                            ( `ZFM_DYN_TABLE_QUERY` )
                            ( `ZFM_DYN_ABAP_RUN` ) ).
        lv_bad = 0.
        LOOP AT lt_names INTO lv_n.
          SELECT SINGLE fmode FROM tfdir WHERE funcname = @lv_n INTO @lv_fmode.
          IF sy-subrc <> 0 OR lv_fmode <> 'R'.
            lv_bad = lv_bad + 1.
          ENDIF.
        ENDLOOP.
        IF lv_bad = 0.
          ls_c-status = c_st_ok.
          ls_c-detail = 'all 3 FMs RFC-enabled (TFDIR-FMODE=R)'.
        ELSE.
          ls_c-status = c_st_fail.
          ls_c-detail = |{ lv_bad } FM(s) missing or not RFC-enabled|.
        ENDIF.
      CATCH cx_root INTO DATA(lx).
        ls_c-status = c_st_fail.
        ls_c-detail = lx->get_text( ).
    ENDTRY.
    APPEND ls_c TO rt_checks.

    " ---- 02 编排器类激活态 ----------------------------------------------
    TRY.
        CLEAR ls_c.
        ls_c-check = '02 Orchestrators active'.
        lt_names = VALUE #( ( `ZCL_DYN_TABLE_WRITE` )
                            ( `ZCL_DYN_TABLE_QUERY` )
                            ( `ZCL_DYN_ABAP_RUN` ) ).
        lv_bad = 0.
        LOOP AT lt_names INTO lv_n.
          lv_cp = |{ lv_n WIDTH = 30 PAD = '=' }| && |CP|.
          SELECT COUNT(*) FROM reposrc
            WHERE prog_name = @lv_cp AND r3state = 'A'
            INTO @lv_cnt.
          IF lv_cnt = 0.
            lv_bad = lv_bad + 1.
          ENDIF.
        ENDLOOP.
        IF lv_bad = 0.
          ls_c-status = c_st_ok.
          ls_c-detail = '3 orchestrator class pools active (REPOSRC A)'.
        ELSE.
          ls_c-status = c_st_fail.
          ls_c-detail = |{ lv_bad } orchestrator(s) not active|.
        ENDIF.
      CATCH cx_root INTO lx.
        ls_c-status = c_st_fail.
        ls_c-detail = lx->get_text( ).
    ENDTRY.
    APPEND ls_c TO rt_checks.

    " ---- 03 ZDYN_MSG 号段齐全 -------------------------------------------
    TRY.
        CLEAR ls_c.
        ls_c-check = '03 ZDYN_MSG inventory'.
        SELECT COUNT(*) FROM t100
          WHERE arbgb = 'ZDYN_MSG' AND sprsl = 'E'
          INTO @lv_cnt.
        eval_msg_count( EXPORTING iv_count  = lv_cnt
                        IMPORTING ev_status = ls_c-status
                                  ev_detail = ls_c-detail ).
      CATCH cx_root INTO lx.
        ls_c-status = c_st_fail.
        ls_c-detail = lx->get_text( ).
    ENDTRY.
    APPEND ls_c TO rt_checks.

    " ---- 04 规则表播种覆盖面（当前 client） ------------------------------
    TRY.
        CLEAR ls_c.
        ls_c-check = |04 Rules coverage (mandt={ sy-mandt })|.
        SELECT COUNT(*) FROM zdyn_tab_rules INTO @lv_total.
        SELECT COUNT(*) FROM zdyn_tab_rules WHERE write_allow = 'X' INTO @lv_w.
        SELECT COUNT(*) FROM zdyn_tab_rules WHERE query_allow = 'X' INTO @lv_q.
        eval_rules( EXPORTING iv_total  = lv_total
                              iv_write  = lv_w
                              iv_query  = lv_q
                    IMPORTING ev_status = ls_c-status
                              ev_detail = ls_c-detail ).
      CATCH cx_root INTO lx.
        ls_c-status = c_st_fail.
        ls_c-detail = lx->get_text( ).
    ENDTRY.
    APPEND ls_c TO rt_checks.

    " ---- 05 SLG0 日志对象 ------------------------------------------------
    TRY.
        CLEAR ls_c.
        ls_c-check = '05 SLG0 object ZDYN/TOOL'.
        SELECT COUNT(*) FROM balobj WHERE object = 'ZDYN' INTO @lv_cnt.
        SELECT COUNT(*) FROM balsub WHERE object = 'ZDYN' AND subobject = 'TOOL' INTO @lv_cnt2.
        IF lv_cnt = 1 AND lv_cnt2 = 1.
          ls_c-status = c_st_ok.
          ls_c-detail = 'BAL audit object/subobject present (SLG0 done)'.
        ELSE.
          ls_c-status = c_st_warn.
          ls_c-detail = 'BAL audit silently degraded (log_id empty) - create ZDYN/TOOL in SLG0'.
        ENDIF.
      CATCH cx_root INTO lx.
        ls_c-status = c_st_fail.
        ls_c-detail = lx->get_text( ).
    ENDTRY.
    APPEND ls_c TO rt_checks.

    " ---- 06 检查点组与 LOG-POINT 开关态 ----------------------------------
    TRY.
        CLEAR ls_c.
        ls_c-check = '06 Checkpoint group ZDYN_CONTROL'.
        SELECT COUNT(*) FROM tadir
          WHERE pgmid = 'R3TR' AND object = 'ACID' AND obj_name = 'ZDYN_CONTROL'
          INTO @lv_cnt.
        IF lv_cnt = 0.
          ls_c-status = c_st_fail.
          ls_c-detail = 'group missing - LOG-POINT compile dependency unmet'.
        ELSE.
          SELECT COUNT(*) FROM aab_id_act WHERE name = 'ZDYN_CONTROL' INTO @lv_cnt2.
          ls_c-status = c_st_ok.
          ls_c-detail = COND string( WHEN lv_cnt2 = 0
                                     THEN 'group present, LOG-POINT OFF (default)'
                                     ELSE 'group present, LOG-POINT ON' ).
        ENDIF.
      CATCH cx_root INTO lx.
        ls_c-status = c_st_fail.
        ls_c-detail = lx->get_text( ).
    ENDTRY.
    APPEND ls_c TO rt_checks.

    " ---- 07 授权自检（当前 RFC 用户） ------------------------------------
    TRY.
        CLEAR ls_c.
        ls_c-check = |07 Authority (user={ sy-uname })|.
        AUTHORITY-CHECK OBJECT 'S_RFC'
          ID 'RFC_TYPE' FIELD 'FUGR'
          ID 'RFC_NAME' FIELD 'ZAI_DYN'
          ID 'ACTVT'    FIELD '03'.
        lv_rc = sy-subrc.
        AUTHORITY-CHECK OBJECT 'S_DEVELOP'
          ID 'DEVCLASS' FIELD '$TMP'
          ID 'OBJTYPE'  FIELD 'PROG'
          ID 'OBJNAME'  FIELD 'ZAI_DYN'
          ID 'P_GROUP'  FIELD ' '
          ID 'ACTVT'    FIELD '01'.
        DATA(lv_rc2) = sy-subrc.
        IF lv_rc <> 0.
          ls_c-status = c_st_fail.
          ls_c-detail = |S_RFC rc={ lv_rc } - grant FUGR=ZAI_DYN ACTVT=03 to the RFC user|.
        ELSEIF lv_rc2 <> 0.
          ls_c-status = c_st_warn.
          ls_c-detail = |S_RFC ok; S_DEVELOP rc={ lv_rc2 } - runner only (expected absent on prod clients)|.
        ELSE.
          ls_c-status = c_st_ok.
          ls_c-detail = 'S_RFC ok; S_DEVELOP ok (runner usable here)'.
        ENDIF.
      CATCH cx_root INTO lx.
        ls_c-status = c_st_fail.
        ls_c-detail = lx->get_text( ).
    ENDTRY.
    APPEND ls_c TO rt_checks.

    " ---- 08 client 提示 --------------------------------------------------
    CLEAR ls_c.
    ls_c-check  = '08 Client policy'.
    ls_c-status = c_st_ok.
    ls_c-detail = |sysid={ sy-sysid } mandt={ sy-mandt }; | &&
                  |keep ZFM_DYN_ABAP_RUN (S_DEVELOP) enabled in dev/test clients only|.
    APPEND ls_c TO rt_checks.
  ENDMETHOD.


  METHOD run_full.
    DATA lt_checks TYPE tt_check.
    lt_checks = run( ).
    ev_data = /ui2/cl_json=>serialize( data = lt_checks ).
    es_result-success = abap_true.
    es_result-msg_no  = zif_dyn_msg_no=>c_no_c_ok.
    es_result-message = zcl_dyn_message=>success( iv_no = zif_dyn_msg_no=>c_no_c_ok
                                                  iv_v1 = |{ lines( lt_checks ) }| ).
    es_result-count   = lines( lt_checks ).
  ENDMETHOD.


  METHOD eval_rules.
    CLEAR: ev_status, ev_detail.
    IF iv_total = 0.
      ev_status = c_st_warn.
      ev_detail = 'rules table empty: query fully denied by design, writer denies all' &&
                  ' - seed ZDYN_TAB_RULES (per client!)'.
      RETURN.
    ENDIF.
    IF iv_query = 0.
      ev_status = c_st_warn.
      ev_detail = 'no QUERY_ALLOW row: query currently denied for every table'.
      RETURN.
    ENDIF.
    IF iv_write = 0.
      ev_status = c_st_warn.
      ev_detail = 'no WRITE_ALLOW row: writer currently denies all tables'.
      RETURN.
    ENDIF.
    ev_status = c_st_ok.
    ev_detail = |total={ iv_total } write_allowed={ iv_write } query_allowed={ iv_query }|.
  ENDMETHOD.


  METHOD eval_msg_count.
    CLEAR: ev_status, ev_detail.
    IF iv_count = c_exp_msg_total.
      ev_status = c_st_ok.
      ev_detail = |{ iv_count } T100 rows (EN) match expected inventory|.
    ELSE.
      ev_status = c_st_fail.
      ev_detail = |{ iv_count } T100 rows (EN), expected { c_exp_msg_total }| &&
                  | - msg XML / constant drift|.
    ENDIF.
  ENDMETHOD.

ENDCLASS.
