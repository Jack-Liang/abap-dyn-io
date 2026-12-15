CLASS zcl_dyn_table_writer DEFINITION
  PUBLIC
  CREATE PUBLIC.

  PUBLIC SECTION.
*----------------------------------------------------------------------*
* 动态写表（表名 + 模式 + JSON 行集合），纯 ABAP 逻辑，不含 RFC 相关形态。
* RFC 入口见函数模块 ZFM_DYN_TABLE_WRITE（薄壳）。
*
*   IV_DATA 只接受 JSON，语法解析在 ZCL_DYN_JSON_ROWS：
*     行集合 = 行对象数组  [{"MANDT":"001","ID":1,"NAME":"a"},
*                          {"ID":2,"NAME":"b"}]
*            或单个行对象  {"ID":1,"NAME":"a"}
*     行对象 = 字段名/值对。字段名不分大小写；值必须是标量：
*            字符串原样；数字按字面量交给目标字段转换（1.5、长整数都
*            不丢精度）；true -> "X"；false / null -> 空
*     嵌套对象/数组、同一行重复字段（大小写不同也算）、空键都报错。
*     旧的 NAME=VALUE; NAME=VALUE 文本格式已停用，不做兼容。
*     值到字段的转换就是 ABAP 的赋值转换：日期/时间要给内部格式
*     （20260101 / 123456），ISO 写法（2026-01-01）不被识别。
*   IV_MODE : M=upsert  I=insert  U=update(整行)  D=delete(仅按主键)
*             P=patch（只改传入的字段，其余保持库中原值）
*   IV_TEST : X=只解析不写库
*   IV_COMMIT: X=写完 COMMIT WORK AND WAIT
*   白名单   : 表 ZDYN_TAB_RULES（TABNAME 为键；WRITE_ALLOW='X' 且未过期才放行，
*              MAX_ROW 给该表单独的行数上限，0 表示用默认 10000）
* 返回：count=处理行数，msg 成功以 "OK:" 开头、失败以 "E:" 开头；
*       文本一律取自消息类 ZDYN_MSG 500-534（经 ZCL_DYN_MESSAGE）
*
* M/I/U/D 都是"整行写"语义：没传的字段按初始值写入，会把库里原值清掉。
* P 走"读-合并-写"：按键 SELECT SINGLE 出原行，只把传入的字段覆盖上去，
* 再整行 UPDATE 回去。传空值（""、null）表示把该字段明确置空。
* P 的并发语义是 last-write-wins，大批量或高并发场景不要用 P。
*----------------------------------------------------------------------*
    TYPES: BEGIN OF ty_result,
             count TYPE i,
             msg   TYPE string,
           END OF ty_result.

    CONSTANTS: c_max_row TYPE i VALUE 10000,
               c_cfg_tab TYPE tabname VALUE 'ZDYN_TAB_RULES'.

    METHODS write
      IMPORTING iv_table        TYPE tabname
                iv_mode         TYPE char1 DEFAULT 'M'
                iv_data         TYPE string
                iv_commit       TYPE char1 DEFAULT 'X'
                iv_test         TYPE char1 DEFAULT ' '
      RETURNING VALUE(rs_result) TYPE ty_result.

  PROTECTED SECTION.
*   配置读取单独抽出来：子类可覆盖，测试时不必碰真表
    METHODS read_policy
      IMPORTING iv_table       TYPE tabname
      EXPORTING ev_exist       TYPE abap_bool
                ev_active      TYPE abap_bool
                ev_max_row     TYPE i
                ev_valid_until TYPE d.

  PRIVATE SECTION.
    TYPES: BEGIN OF ty_meta,
             exists   TYPE abap_bool,
             tabclass TYPE dd02l-tabclass,
             authgrp  TYPE dd02l-authclass,
             clidep   TYPE dd02l-clidep,
             msg      TYPE string,
           END OF ty_meta.

    TYPES: BEGIN OF ty_key,
             fieldname TYPE fieldname,
             datatype  TYPE dd03l-datatype,
           END OF ty_key.

    TYPES: ty_key_tab TYPE STANDARD TABLE OF ty_key WITH DEFAULT KEY.
    TYPES: ty_fld_tab TYPE STANDARD TABLE OF fieldname WITH DEFAULT KEY.

    METHODS check_table
      IMPORTING iv_table       TYPE tabname
      RETURNING VALUE(rs_meta) TYPE ty_meta.

    METHODS check_policy
      IMPORTING iv_table TYPE tabname
                iv_authgrp TYPE dd02l-authclass
      EXPORTING ev_ok    TYPE abap_bool
                ev_max   TYPE i
                ev_msg   TYPE string.

    METHODS load_keys
      IMPORTING iv_table      TYPE tabname
      RETURNING VALUE(rt_key) TYPE ty_key_tab.

    METHODS patch_row
      IMPORTING iv_table         TYPE tabname
                iv_row           TYPE i
                io_struc         TYPE REF TO cl_abap_structdescr
                ir_line          TYPE REF TO data
                it_given         TYPE ty_fld_tab
                it_key           TYPE ty_key_tab
      RETURNING VALUE(rv_msg)    TYPE string.
ENDCLASS.



CLASS zcl_dyn_table_writer IMPLEMENTATION.

  METHOD write.
    DATA: lv_tab   TYPE tabname,
          lv_mode  TYPE char1,
          lt_rows  TYPE zif_dyn_row_source=>tt_rows,
          lt_given TYPE ty_fld_tab,
          lt_key   TYPE ty_key_tab,
          ls_meta  TYPE ty_meta,
          lv_max   TYPE i,
          lv_row   TYPE i,
          lv_subrc TYPE i.

    DATA: lo_struc TYPE REF TO cl_abap_structdescr,
          lo_table TYPE REF TO cl_abap_tabledescr,
          lr_line  TYPE REF TO data,
          lr_tab   TYPE REF TO data,
          lx_err   TYPE REF TO cx_root.

    FIELD-SYMBOLS: <ls_line>  TYPE any,
                   <lt_tab>   TYPE STANDARD TABLE,
                   <lv_field> TYPE any,
                   <ls_row>   TYPE zif_dyn_row_source=>ty_row,
                   <ls_pair>  TYPE zif_dyn_row_source=>ty_pair.

*-- 1. 入参校验 -------------------------------------------------------
    lv_tab  = to_upper( iv_table ).
    lv_mode = to_upper( iv_mode ).
    IF lv_mode IS INITIAL.
      lv_mode = 'M'.
    ENDIF.
    IF lv_tab IS INITIAL.
      rs_result-msg = zcl_dyn_message=>error( iv_no = 500 ).
      RETURN.
    ENDIF.
    IF strlen( lv_mode ) <> 1 OR lv_mode NA 'MIUDP'.
      rs_result-msg = zcl_dyn_message=>error( iv_no = 501 iv_v1 = lv_mode ).
      RETURN.
    ENDIF.
    IF iv_data IS INITIAL.
      rs_result-msg = zcl_dyn_message=>error( iv_no = 502 ).
      RETURN.
    ENDIF.

*-- 2. 表元数据与权限 -------------------------------------------------
    ls_meta = check_table( lv_tab ).
    IF ls_meta-exists <> abap_true.
      rs_result-msg = ls_meta-msg.
      RETURN.
    ENDIF.
    IF ls_meta-tabclass <> 'TRANSP' AND ls_meta-tabclass <> 'POOL'
       AND ls_meta-tabclass <> 'CLUSTER'.
      rs_result-msg = zcl_dyn_message=>error( iv_no = 504 iv_v1 = lv_tab
                                              iv_v2 = ls_meta-tabclass ).
      RETURN.
    ENDIF.
    check_policy( EXPORTING iv_table  = lv_tab
                            iv_authgrp = ls_meta-authgrp
                  IMPORTING ev_ok     = DATA(lv_ok)
                            ev_max    = lv_max
                            ev_msg    = DATA(lv_pmsg) ).
    IF lv_ok <> abap_true.
      rs_result-msg = lv_pmsg.
      RETURN.
    ENDIF.

*-- 3. 运行期构造行类型 -----------------------------------------------
    TRY.
        lo_struc ?= cl_abap_structdescr=>describe_by_name( lv_tab ).
        lo_table  = cl_abap_tabledescr=>create(
                      p_line_type  = lo_struc
                      p_table_kind = cl_abap_tabledescr=>tablekind_std ).
        CREATE DATA lr_tab  TYPE HANDLE lo_table.
        CREATE DATA lr_line TYPE HANDLE lo_struc.
        ASSIGN lr_tab->*  TO <lt_tab>.
        ASSIGN lr_line->* TO <ls_line>.
      CATCH cx_root INTO lx_err.
        rs_result-msg = zcl_dyn_message=>error( iv_no = 529 iv_v1 = lv_tab
                                                iv_detail = lx_err->get_text( ) ).
        RETURN.
    ENDTRY.

    lt_key = load_keys( lv_tab ).

*-- 4. 解析 JSON 行集合（只做语法层，不碰 DDIC）----------------------
    DATA(ls_parsed) = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( iv_data ).
    IF ls_parsed-error IS NOT INITIAL.
      rs_result-msg = ls_parsed-error.
      RETURN.
    ENDIF.
    lt_rows = ls_parsed-rows.
    IF lines( lt_rows ) > lv_max.
      rs_result-msg = zcl_dyn_message=>error( iv_no = 509 iv_v1 = lv_tab iv_v2 = lv_max ).
      RETURN.
    ENDIF.

*-- 5. 逐行：字段存在性 + 类型转换 -----------------------------------
    LOOP AT lt_rows ASSIGNING <ls_row>.
      lv_row = sy-tabix.
      CLEAR: <ls_line>, lt_given.
      LOOP AT <ls_row>-pairs ASSIGNING <ls_pair>.
*       ASSIGN 不区分大小写；名字超过 30 位或不存在都是 sy-subrc = 4
        ASSIGN COMPONENT <ls_pair>-name OF STRUCTURE <ls_line> TO <lv_field>.
        IF sy-subrc <> 0.
          rs_result-msg = zcl_dyn_message=>error( iv_no = 518 iv_v1 = lv_row
                                                  iv_v2 = lv_tab iv_v3 = <ls_pair>-name ).
          RETURN.
        ENDIF.
        TRY.
*           值统一是字符串，靠赋值转换落到目标类型；转不了抛异常
            <lv_field> = <ls_pair>-value.
          CATCH cx_root.
            rs_result-msg = zcl_dyn_message=>error( iv_no = 519 iv_v1 = lv_row
                                                    iv_v2 = <ls_pair>-name
                                                    iv_v3 = <ls_pair>-value ).
            RETURN.
        ENDTRY.
*       P 模式要记住"这一行到底传了哪些字段"，包括显式传空值的
        APPEND <ls_pair>-name TO lt_given.
      ENDLOOP.

*     客户字段兜底（表若 CLIDEP=X 且调用方没给 MANDT）
      IF ls_meta-clidep = 'X'.
        ASSIGN COMPONENT 'MANDT' OF STRUCTURE <ls_line> TO <lv_field>.
        IF sy-subrc = 0 AND <lv_field> IS INITIAL.
          <lv_field> = sy-mandt.
        ENDIF.
      ENDIF.

*     主键不能为空，否则会写出垃圾行
      IF lv_mode <> 'I'.
        LOOP AT lt_key INTO DATA(ls_key).
          ASSIGN COMPONENT ls_key-fieldname OF STRUCTURE <ls_line> TO <lv_field>.
          IF sy-subrc = 0 AND <lv_field> IS INITIAL.
            rs_result-msg = zcl_dyn_message=>error( iv_no = 520 iv_v1 = lv_row
                                                    iv_v2 = ls_key-fieldname ).
            RETURN.
          ENDIF.
        ENDLOOP.
      ENDIF.

*-- 5b. P 模式：逐行读-合并-写 --------------------------------------
      IF lv_mode = 'P'.
        IF iv_test = 'X'.
          CONTINUE.
        ENDIF.
        rs_result-msg = patch_row( iv_table = lv_tab
                                   iv_row   = lv_row
                                   io_struc = lo_struc
                                   ir_line  = lr_line
                                   it_given = lt_given
                                   it_key   = lt_key ).
        IF rs_result-msg IS NOT INITIAL.
          ROLLBACK WORK.
          RETURN.
        ENDIF.
        CONTINUE.
      ENDIF.

      APPEND <ls_line> TO <lt_tab>.
    ENDLOOP.

*-- 6. P 模式的收尾（不走内表批量路径）------------------------------
    IF lv_mode = 'P'.
      rs_result-count = lv_row.
      IF iv_test = 'X'.
        rs_result-msg = zcl_dyn_message=>success( iv_no = 531 iv_v1 = lv_row ).
        RETURN.
      ENDIF.
      IF iv_commit = 'X'.
        COMMIT WORK AND WAIT.
      ENDIF.
      rs_result-msg = zcl_dyn_message=>success( iv_no = 532 iv_v1 = lv_tab iv_v2 = lv_row ).
      RETURN.
    ENDIF.

    rs_result-count = lines( <lt_tab> ).
    IF rs_result-count = 0.
      rs_result-msg = zcl_dyn_message=>error( iv_no = 530 ).
      RETURN.
    ENDIF.

    IF iv_test = 'X'.
      rs_result-msg = zcl_dyn_message=>success( iv_no = 531 iv_v1 = rs_result-count ).
      RETURN.
    ENDIF.

*-- 7. 写库（整行语义）----------------------------------------------
    TRY.
        CASE lv_mode.
          WHEN 'I'.
            INSERT (lv_tab) FROM TABLE <lt_tab> ACCEPTING DUPLICATE KEYS.
          WHEN 'U'.
            UPDATE (lv_tab) FROM TABLE <lt_tab>.
          WHEN 'D'.
            DELETE (lv_tab) FROM TABLE <lt_tab>.
          WHEN 'M'.
            MODIFY (lv_tab) FROM TABLE <lt_tab>.
        ENDCASE.
        lv_subrc = sy-subrc.
      CATCH cx_root INTO lx_err.
        rs_result-msg = zcl_dyn_message=>error( iv_no = 528 iv_v1 = lv_tab
                                                iv_detail = lx_err->get_text( ) ).
        ROLLBACK WORK.
        RETURN.
    ENDTRY.

* sy-subrc = 4 意为"部分行未处理"（重复键被跳过 / 目标行不存在），
* 已处理的行走正常提交，不能整体 ROLLBACK
    IF lv_subrc <> 0 AND lv_subrc <> 4.
      rs_result-msg = zcl_dyn_message=>error( iv_no = 527 iv_v1 = lv_tab iv_v2 = lv_subrc ).
      ROLLBACK WORK.
      RETURN.
    ENDIF.

    IF iv_commit = 'X'.
      COMMIT WORK AND WAIT.
    ENDIF.

    IF lv_subrc = 4.
      rs_result-msg = zcl_dyn_message=>success( iv_no = 533 iv_v1 = lv_tab
                                                iv_v2 = lv_mode iv_v3 = rs_result-count ).
    ELSE.
      rs_result-msg = zcl_dyn_message=>success( iv_no = 534 iv_v1 = lv_tab
                                                iv_v2 = lv_mode iv_v3 = rs_result-count ).
    ENDIF.
  ENDMETHOD.


  METHOD read_policy.
    SELECT SINGLE write_allow max_row valid_until FROM zdyn_tab_rules
           INTO (ev_active, ev_max_row, ev_valid_until)
           WHERE tabname = iv_table.
    ev_exist = COND abap_bool( WHEN sy-subrc = 0 THEN abap_true ELSE abap_false ).
  ENDMETHOD.


  METHOD check_table.
    SELECT SINGLE tabclass authclass clidep FROM dd02l
           INTO (rs_meta-tabclass, rs_meta-authgrp, rs_meta-clidep)
           WHERE tabname = iv_table AND as4local = 'A'.
    IF sy-subrc <> 0.
      rs_meta-exists = abap_false.
      rs_meta-msg    = zcl_dyn_message=>error( iv_no = 503 iv_v1 = iv_table ).
      RETURN.
    ENDIF.
    rs_meta-exists = abap_true.
  ENDMETHOD.


  METHOD check_policy.
    DATA: lv_exist TYPE abap_bool,
          lv_act   TYPE abap_bool,
          lv_cfgmx TYPE i,
          lv_valid TYPE d.

    ev_ok  = abap_false.
    ev_max = c_max_row.

*   白名单：规则表驱动（ZDYN_TAB_RULES，与 query 的白/黑名单合为一表）
    read_policy( EXPORTING iv_table       = iv_table
                 IMPORTING ev_exist       = lv_exist
                           ev_active      = lv_act
                           ev_max_row     = lv_cfgmx
                           ev_valid_until = lv_valid ).
    IF lv_exist <> abap_true.
      ev_msg = zcl_dyn_message=>error( iv_no = 505 iv_v1 = iv_table iv_v2 = c_cfg_tab ).
      RETURN.
    ENDIF.
    IF lv_act <> 'X'.
      ev_msg = zcl_dyn_message=>error( iv_no = 506 iv_v1 = iv_table iv_v2 = c_cfg_tab ).
      RETURN.
    ENDIF.
    IF lv_valid IS NOT INITIAL AND lv_valid < sy-datum.
      ev_msg = zcl_dyn_message=>error( iv_no = 507 iv_v1 = iv_table iv_v2 = lv_valid ).
      RETURN.
    ENDIF.
    IF lv_cfgmx > 0 AND lv_cfgmx < ev_max.
      ev_max = lv_cfgmx.
    ENDIF.

    AUTHORITY-CHECK OBJECT 'S_TABU_DIS'
      ID 'ACTVT'     FIELD '02'
      ID 'DICBERCLS' FIELD iv_authgrp.
    IF sy-subrc <> 0.
      ev_msg = zcl_dyn_message=>error( iv_no = 508 iv_v1 = iv_authgrp ).
      RETURN.
    ENDIF.

    ev_ok = abap_true.
  ENDMETHOD.


  METHOD load_keys.
    SELECT fieldname datatype FROM dd03l INTO TABLE rt_key
      WHERE tabname = iv_table AND as4local = 'A' AND keyflag = 'X'
        AND fieldname NOT LIKE '.%'.
    SORT rt_key BY fieldname.
  ENDMETHOD.


  METHOD patch_row.
    DATA: lv_where TYPE string,
          lv_cond  TYPE string,
          lv_val   TYPE string,
          lr_old   TYPE REF TO data.

    FIELD-SYMBOLS: <ls_in>    TYPE any,
                   <ls_old>   TYPE any,
                   <lv_field> TYPE any,
                   <lv_new>   TYPE any.

    ASSIGN ir_line->* TO <ls_in>.

*   原行单独建一个 work area：它只用来提供"未传字段的现值"
    CREATE DATA lr_old TYPE HANDLE io_struc.
    ASSIGN lr_old->* TO <ls_old>.
    IF sy-subrc <> 0.
      rv_msg = zcl_dyn_message=>error( iv_no = 522 iv_v1 = iv_row iv_v2 = iv_table ).
      RETURN.
    ENDIF.

*   按主键拼 WHERE：字符类加引号并转义单引号，数值类裸写
    LOOP AT it_key INTO DATA(ls_key).
      ASSIGN COMPONENT ls_key-fieldname OF STRUCTURE <ls_in> TO <lv_field>.
      lv_val = <lv_field>.
      CASE ls_key-datatype.
        WHEN 'CHAR' OR 'NUMC' OR 'DATS' OR 'TIMS' OR 'CLNT'
          OR 'LANG' OR 'UNIT' OR 'CUKY' OR 'LCHR'.
          SHIFT lv_val RIGHT DELETING TRAILING space.
          REPLACE ALL OCCURRENCES OF '''' IN lv_val WITH ''''''.
          lv_cond = |{ ls_key-fieldname } = '{ lv_val }'|.
        WHEN OTHERS.
          CONDENSE lv_val.
          lv_cond = |{ ls_key-fieldname } = { lv_val }|.
      ENDCASE.
      IF lv_where IS INITIAL.
        lv_where = lv_cond.
      ELSE.
        lv_where = |{ lv_where } AND { lv_cond }|.
      ENDIF.
    ENDLOOP.

    IF lv_where IS INITIAL.
      rv_msg = zcl_dyn_message=>error( iv_no = 521 iv_v1 = iv_row iv_v2 = iv_table ).
      RETURN.
    ENDIF.

*   读原行（只作为"未传字段的现值来源"）
    TRY.
*       用 CORRESPONDING FIELDS OF：方法里 SELECT SINGLE * 对动态构造的
*       work area 会做严格长度校验（实测长度一致仍报 not long enough），
*       按字段名映射既规避该限制，语义也仍然是"按字段取原值"
        SELECT SINGLE * FROM (iv_table)
          INTO CORRESPONDING FIELDS OF <ls_old> WHERE (lv_where).
      CATCH cx_root INTO DATA(lx_err).
        rv_msg = zcl_dyn_message=>error( iv_no = 523 iv_v1 = iv_row iv_v2 = iv_table
                                        iv_detail = lx_err->get_text( ) ).
        RETURN.
    ENDTRY.
    IF sy-subrc <> 0.
      rv_msg = zcl_dyn_message=>error( iv_no = 524 iv_v1 = iv_row iv_v2 = iv_table
                                        iv_detail = lv_where ).
      RETURN.
    ENDIF.

*   只覆盖调用方给的字段，其余保持库里现值
    LOOP AT it_given INTO DATA(lv_name).
      ASSIGN COMPONENT lv_name OF STRUCTURE <ls_old> TO <lv_new>.
      IF sy-subrc <> 0.
        CONTINUE.
      ENDIF.
      ASSIGN COMPONENT lv_name OF STRUCTURE <ls_in> TO <lv_field>.
      <lv_new> = <lv_field>.
    ENDLOOP.

    TRY.
        UPDATE (iv_table) FROM <ls_old>.
      CATCH cx_root INTO lx_err.
        rv_msg = zcl_dyn_message=>error( iv_no = 525 iv_v1 = iv_row iv_v2 = iv_table
                                        iv_detail = lx_err->get_text( ) ).
        RETURN.
    ENDTRY.
    IF sy-subrc <> 0.
      rv_msg = zcl_dyn_message=>error( iv_no = 526 iv_v1 = iv_row iv_v2 = iv_table
                                        iv_v3 = sy-subrc ).
      RETURN.
    ENDIF.
  ENDMETHOD.

ENDCLASS.
