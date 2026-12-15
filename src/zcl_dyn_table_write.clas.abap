CLASS zcl_dyn_table_write DEFINITION
  PUBLIC
  FINAL
  CREATE PRIVATE.

  PUBLIC SECTION.
*----------------------------------------------------------------------*
* 写路径编排器（FINAL，依赖注入）：工厂 create( ) 可选注入五个依赖，
* 缺省 = 生产实现（D5）；测试用替身走同一入口。
*
*   流程：入参校验（500/501/502/535 字节上限）
*     -> 表元数据与准入（503/504 仅 TRANSP/505-507 规则/537 自引用/508 授权）
*     -> 入口 LOG-POINT（ZDYN_CONTROL SUBKEY 'WRITE'，SAAB/API 按需开，
*        默认 OFF = 无操作）+ BAL 审计入口
*     -> 解析（行集合）
*     -> 全量行级校验（536 异 client / 520 键空，收集不中断）
*     -> 有错短路返回 et_errors（D8 有错全不写）
*     -> 策略执行（工厂 CASE 5 模式）-> 错误合并 -> commit/rollback 决策
*
*   对外信封 ZDYN_S_RESULT：成功 success=X + count + msg_no(531/533/534)
*     + message + log_id；失败 success=空 + msg_no + message。
*     msg_no='000' 表示文本型错误（无号，如解析器原话），详见 message。
*   行级错误（518/519/520/536/524）在 et_errors 里逐行全量收集。
*
*   IV_DRYRUN='X'：走完校验不执行策略（不读库、不校验目标行存在），
*   count = 解析出的行数（消息 531）。
*----------------------------------------------------------------------*
    " IV_DATA 字节上限（D7；UTF-8 字节数）
    CONSTANTS c_max_bytes TYPE i VALUE 10000000.
    " MAX_ROW=0 时的默认行数上限
    CONSTANTS c_default_max_row TYPE i VALUE 10000.
    " 合法写模式字母表（评审 2026-12-15 P3：与 create_strategy 的 CASE 单源，
    " 加新模式只改这里 + CASE 各一行；策略未绑定兜底见 write 步骤 7）
    CONSTANTS c_valid_modes TYPE c LENGTH 5 VALUE 'MIUDP'.

    CLASS-METHODS create
      IMPORTING io_row_source      TYPE REF TO zif_dyn_row_source OPTIONAL
                io_meta            TYPE REF TO zif_dyn_table_meta OPTIONAL
                io_rules           TYPE REF TO zif_dyn_rule_source OPTIONAL
                io_auth            TYPE REF TO zif_dyn_authority OPTIONAL
                io_audit           TYPE REF TO zif_dyn_audit OPTIONAL
      RETURNING VALUE(ro_instance) TYPE REF TO zcl_dyn_table_write.

    METHODS write
      IMPORTING iv_table  TYPE tabname
                iv_mode   TYPE char1 DEFAULT 'M'
                iv_data   TYPE string
                iv_commit TYPE abap_boolean DEFAULT abap_true
                iv_dryrun TYPE abap_boolean DEFAULT abap_false
      EXPORTING es_result TYPE zdyn_s_result
                et_errors TYPE zdyn_t_row_error.

  PRIVATE SECTION.
    DATA: mo_rows  TYPE REF TO zif_dyn_row_source,
          mo_meta  TYPE REF TO zif_dyn_table_meta,
          mo_rules TYPE REF TO zif_dyn_rule_source,
          mo_auth  TYPE REF TO zif_dyn_authority,
          mo_audit TYPE REF TO zif_dyn_audit.

    METHODS constructor
      IMPORTING io_row_source TYPE REF TO zif_dyn_row_source OPTIONAL
                io_meta       TYPE REF TO zif_dyn_table_meta OPTIONAL
                io_rules      TYPE REF TO zif_dyn_rule_source OPTIONAL
                io_auth       TYPE REF TO zif_dyn_authority OPTIONAL
                io_audit      TYPE REF TO zif_dyn_audit OPTIONAL.

    " 策略工厂：CASE 5 固定模式，不做配置表
    METHODS create_strategy
      IMPORTING iv_mode            TYPE char1
      RETURNING VALUE(ro_strategy) TYPE REF TO zif_dyn_write_mode.

    " 行级全量校验（收集不中断）：536 异 client / 520 键空
    METHODS collect_row_errors
      IMPORTING iv_mode   TYPE char1
                it_rows   TYPE zif_dyn_row_source=>tt_rows
                it_key    TYPE zif_dyn_table_meta=>tt_key_fields
      RETURNING VALUE(rt_errors) TYPE zdyn_t_row_error.

    METHODS fail
      IMPORTING iv_no     TYPE symsgno
                iv_v1     TYPE any OPTIONAL
                iv_v2     TYPE any OPTIONAL
                iv_v3     TYPE any OPTIONAL
      CHANGING  cs_result TYPE zdyn_s_result.

    METHODS fail_text
      IMPORTING iv_message TYPE string
      CHANGING  cs_result  TYPE zdyn_s_result.
ENDCLASS.



CLASS zcl_dyn_table_write IMPLEMENTATION.


  METHOD create.
    ro_instance = NEW zcl_dyn_table_write(
                    io_row_source = io_row_source
                    io_meta       = io_meta
                    io_rules      = io_rules
                    io_auth       = io_auth
                    io_audit      = io_audit ).
  ENDMETHOD.


  METHOD constructor.
    mo_rows = io_row_source.
    mo_meta = io_meta.
    mo_rules = io_rules.
    mo_auth = io_auth.
    mo_audit = io_audit.
    IF mo_rows IS NOT BOUND.
      mo_rows = NEW zcl_dyn_json_rows( ).
    ENDIF.
    IF mo_meta IS NOT BOUND.
      mo_meta = NEW zcl_dyn_meta_ddic( ).
    ENDIF.
    IF mo_rules IS NOT BOUND.
      mo_rules = NEW zcl_dyn_rule_db( ).
    ENDIF.
    IF mo_auth IS NOT BOUND.
      mo_auth = NEW zcl_dyn_auth_sap( ).
    ENDIF.
    IF mo_audit IS NOT BOUND.
      mo_audit = NEW zcl_dyn_audit_bal( ).
    ENDIF.
  ENDMETHOD.


  METHOD write.
    DATA: ls_meta   TYPE zif_dyn_table_meta=>ty_table_meta,
          ls_rule   TYPE zif_dyn_rule_source=>ty_write_rule,
          lt_rows   TYPE zif_dyn_row_source=>tt_rows,
          lt_key    TYPE zif_dyn_table_meta=>tt_key_fields,
          lo_struct TYPE REF TO cl_abap_structdescr,
          lo_strat  TYPE REF TO zif_dyn_write_mode,
          lv_table  TYPE tabname,
          lv_mode   TYPE char1,
          lv_err    TYPE string,
          lv_no     TYPE symsgno,
          lv_max    TYPE i,
          lv_subrc  TYPE i,
          lv_log    TYPE string,
          lt_strat_err TYPE zdyn_t_row_error.
    CLEAR: es_result, et_errors.
    " 入口完整载荷留痕（检查点组 ZDYN_CONTROL，SAAB/API 按需开；默认 OFF = 无操作）
    LOG-POINT ID zdyn_control SUBKEY 'WRITE' FIELDS iv_table iv_mode iv_commit iv_dryrun iv_data.

*-- 1. 入参校验 ------------------------------------------------------
    lv_table = to_upper( iv_table ).
    lv_mode = to_upper( iv_mode ).
    IF lv_table IS INITIAL.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_table_empty CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    IF lv_mode NA c_valid_modes.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_mode_invalid iv_v1 = lv_mode CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    IF iv_data IS INITIAL.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_data_empty CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    " 字节上限（D7）：UTF-8 字节数（中文/emoji 按真实字节计）
    DATA(lv_bytes) = xstrlen( cl_abap_conv_codepage=>create_out( )->convert( iv_data ) ).
    IF lv_bytes > c_max_bytes.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_byte_limit iv_v1 = c_max_bytes CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.

*-- 2. 表元数据与准入 ------------------------------------------------
    ls_meta = mo_meta->get_table_meta( lv_table ).
    IF ls_meta-exists <> abap_true.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_table_missing iv_v1 = lv_table CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    IF ls_meta-tabclass <> 'TRANSP'.
      " v2 安全红线 D7：仅 TRANSP 可写（池表/簇表写必然运行期错误）
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_not_transp
            iv_v1 = lv_table iv_v2 = ls_meta-tabclass CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    ls_rule = mo_rules->get_write_rule( EXPORTING iv_table = lv_table IMPORTING ev_no = lv_no ).
    IF lv_no <> '000'.
      " 自引用硬拒绝（537）：规则表不可经本工具改写
      fail( EXPORTING iv_no = lv_no CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    IF ls_rule-exist <> abap_true.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_rule_missing
            iv_v1 = lv_table iv_v2 = 'ZDYN_TAB_RULES' CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    IF ls_rule-write_allow <> abap_true.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_rule_off
            iv_v1 = lv_table iv_v2 = 'ZDYN_TAB_RULES' CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    IF ls_rule-valid_until IS NOT INITIAL AND ls_rule-valid_until < sy-datum.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_rule_expired
            iv_v1 = lv_table iv_v2 = ls_rule-valid_until CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    lv_max = c_default_max_row.
    IF ls_rule-max_row > 0 AND ls_rule-max_row < lv_max.
      lv_max = ls_rule-max_row.
    ENDIF.
    IF mo_auth->check_tabu_write( ls_meta-authgrp ) = abap_false.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_tabu_write_missing
            iv_v1 = ls_meta-authgrp CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.

*-- 3. BAL 审计入口 --------------------------------------------------
    lv_log = mo_audit->log_call( iv_tool          = 'WRITE'
                                 iv_params_summary = |{ lv_table } mode { lv_mode }| ).
    es_result-log_id = lv_log.

*-- 4. 解析 ----------------------------------------------------------
    DATA(ls_parsed) = mo_rows->parse( iv_data ).
    IF ls_parsed-error IS NOT INITIAL.
      " 解析错误文本无号（msg_no='000'），原话在 message
      fail_text( EXPORTING iv_message = ls_parsed-error CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    lt_rows = ls_parsed-rows.
    IF lines( lt_rows ) = 0.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_no_data_row CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    IF lines( lt_rows ) > lv_max.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_row_limit
            iv_v1 = lv_table iv_v2 = lv_max CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.

*-- 5. 行级全量校验（收集不中断；有错短路，D8 有错全不写）------------
    lt_key = mo_meta->get_key_fields( lv_table ).
    et_errors = collect_row_errors( iv_mode  = lv_mode
                                    it_rows  = lt_rows
                                    it_key   = lt_key ).
    IF et_errors IS NOT INITIAL.
      es_result-success = abap_false.
      es_result-msg_no = et_errors[ 1 ]-msg_no.
      es_result-message = et_errors[ 1 ]-message.
      RETURN.
    ENDIF.

*-- 6. 行类型（策略载体）----------------------------------------------
    lo_struct = mo_meta->get_struct_descr( EXPORTING iv_table = lv_table IMPORTING ev_error = lv_err ).
    IF lv_err IS NOT INITIAL.
      fail_text( EXPORTING iv_message = lv_err CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.

*-- 7. dryrun / 策略执行 ----------------------------------------------
    IF iv_dryrun = abap_true.
      es_result-success = abap_true.
      es_result-msg_no = zif_dyn_msg_no=>c_no_ok_dryrun.
      es_result-message = zcl_dyn_message=>success( iv_no = zif_dyn_msg_no=>c_no_ok_dryrun
                                                    iv_v1 = lines( lt_rows ) ).
      es_result-count = lines( lt_rows ).
      RETURN.
    ENDIF.
    lo_strat = create_strategy( lv_mode ).
    IF lo_strat IS NOT BOUND.
      " 防御：字母表与 CASE 失配时绝不带未绑定引用调 execute（501）
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_mode_invalid iv_v1 = lv_mode CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    lv_subrc = lo_strat->execute( EXPORTING iv_table      = lv_table
                                            it_rows       = lt_rows
                                            io_struct     = lo_struct
                                            it_key        = lt_key
                                  IMPORTING ev_error      = lv_err
                                            et_row_errors = lt_strat_err ).
    APPEND LINES OF lt_strat_err TO et_errors.
    IF lv_err IS NOT INITIAL.
      fail_text( EXPORTING iv_message = lv_err CHANGING cs_result = es_result ).
      ROLLBACK WORK.        " 策略运行期失败：回滚由编排器做
      RETURN.
    ENDIF.
    IF et_errors IS NOT INITIAL.
      " PATCH 缺行等行级失败：有错全不写（已写的行回滚）
      es_result-success = abap_false.
      es_result-msg_no = et_errors[ 1 ]-msg_no.
      es_result-message = et_errors[ 1 ]-message.
      ROLLBACK WORK.
      RETURN.
    ENDIF.

*-- 8. 提交决策 --------------------------------------------------------
    es_result-success = abap_true.
    es_result-count = lines( lt_rows ).
    IF iv_commit = abap_true.
      COMMIT WORK AND WAIT.
    ENDIF.
    IF lv_subrc = 4.
      es_result-msg_no = zif_dyn_msg_no=>c_no_ok_partial.
      es_result-message = zcl_dyn_message=>success( iv_no = zif_dyn_msg_no=>c_no_ok_partial
                                                    iv_v1 = lv_table iv_v2 = lv_mode iv_v3 = es_result-count ).
    ELSE.
      es_result-msg_no = zif_dyn_msg_no=>c_no_ok_submitted.
      es_result-message = zcl_dyn_message=>success( iv_no = zif_dyn_msg_no=>c_no_ok_submitted
                                                    iv_v1 = lv_table iv_v2 = lv_mode iv_v3 = es_result-count ).
    ENDIF.
  ENDMETHOD.


  METHOD create_strategy.
    CASE iv_mode.
      WHEN 'I'.
        ro_strategy = NEW zcl_dyn_insert( ).
      WHEN 'U'.
        ro_strategy = NEW zcl_dyn_update( ).
      WHEN 'D'.
        ro_strategy = NEW zcl_dyn_delete( ).
      WHEN 'M'.
        ro_strategy = NEW zcl_dyn_modify( ).
      WHEN 'P'.
        ro_strategy = NEW zcl_dyn_patch( io_meta = mo_meta ).
    ENDCASE.
  ENDMETHOD.


  METHOD collect_row_errors.
    FIELD-SYMBOLS: <ls_row> TYPE zif_dyn_row_source=>ty_row,
                   <ls_pair> TYPE zif_dyn_row_source=>ty_pair,
                   <ls_key>  TYPE zif_dyn_table_meta=>ty_key_field.
    LOOP AT it_rows ASSIGNING <ls_row>.
      DATA(lv_row_no) = sy-tabix.
      " 异 client 硬拒绝（D7）：MANDT 显式非本 client -> 行错误 536
      LOOP AT <ls_row>-pairs ASSIGNING <ls_pair>.
        IF <ls_pair>-name = 'MANDT' AND <ls_pair>-value <> sy-mandt.
          APPEND VALUE #( row    = lv_row_no
                          msg_no = zif_dyn_msg_no=>c_no_cross_client
                          message = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_cross_client
                                                            iv_v1 = <ls_pair>-value
                                                            iv_v2 = sy-mandt ) )
                 TO rt_errors.
          EXIT.
        ENDIF.
      ENDLOOP.
      " 主键为空硬拒绝（红线 §5.2；I 模式允许空主键）
      IF iv_mode <> 'I'.
        LOOP AT it_key ASSIGNING <ls_key>.
          READ TABLE <ls_row>-pairs WITH KEY name = <ls_key>-fieldname ASSIGNING <ls_pair>.
          IF sy-subrc <> 0 OR <ls_pair>-value IS INITIAL.
            APPEND VALUE #( row    = lv_row_no
                            msg_no = zif_dyn_msg_no=>c_no_key_empty
                            message = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_key_empty
                                                              iv_v1 = lv_row_no
                                                              iv_v2 = <ls_key>-fieldname ) )
                   TO rt_errors.
            EXIT.
          ENDIF.
        ENDLOOP.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD fail.
    " 信封失败形态唯一事实源在 ZCL_DYN_MESSAGE（评审 2026-12-15 P3）
    zcl_dyn_message=>fill_error( EXPORTING iv_no     = iv_no
                                           iv_v1     = iv_v1
                                           iv_v2     = iv_v2
                                           iv_v3     = iv_v3
                                 CHANGING  cs_result = cs_result ).
  ENDMETHOD.


  METHOD fail_text.
    zcl_dyn_message=>fill_text( EXPORTING iv_message = iv_message
                                CHANGING  cs_result  = cs_result ).
  ENDMETHOD.
ENDCLASS.

