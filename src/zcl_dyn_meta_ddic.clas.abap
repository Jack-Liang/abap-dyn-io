CLASS zcl_dyn_meta_ddic DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
*----------------------------------------------------------------------*
* ZIF_DYN_TABLE_META 的 SAP 实现：DD02L / DD03L / RTTI。
*   get_table_meta  : DD02L 活跃版本（as4local = 'A'），表不存在/未激活
*                     给 503 文本（rs_meta-msg）
*   get_key_fields  : DD03L keyflag='X'，按字段名排序（v1 load_keys 语义）
*   get_struct_descr: RTTI describe_by_name（失败给 529 文本）
*   build_key_where : 主键 WHERE 片段 —— 转义红线，自 v1 patch_row 迁移
*                     并补强：字符类加引号并转义单引号；数值类白名单裸写；
*                     其余类型（RAW/LRAW/STRG 等）一律 ev_error（539）
*   build_literal   : SET 值字面量 —— 同一白名单/转义规则，PATCH 的
*                     UPDATE SET 子句专用（D8：P 模式不再读-合并-写）
* 转义红线（开发计划 §5.1）：动态 WHERE/SET 值一律经本类构造，调用方
* 禁止绕过直拼字符串。
* 错误不抛异常，ev_error 文本经 ZCL_DYN_MESSAGE（号经 zif_dyn_msg_no）。
* 纯逻辑部分（build_key_where / build_literal）由本地测试类直驱，
* 不碰 DDIC（测试矩阵：META_DDIC | 纯逻辑部分）。
*----------------------------------------------------------------------*
    INTERFACES zif_dyn_table_meta.

  PRIVATE SECTION.
    " 字符类加引号并转义单引号（与 v1 patch_row 一致）；数值白名单裸写；
    " 其余一切类型不允许进动态语句
    METHODS is_charlike_type
      IMPORTING iv_datatype   TYPE dd03l-datatype
      RETURNING VALUE(rv_yes) TYPE abap_bool.
    METHODS is_numeric_type
      IMPORTING iv_datatype   TYPE dd03l-datatype
      RETURNING VALUE(rv_yes) TYPE abap_bool.
    METHODS build_value_literal
      IMPORTING iv_value     TYPE string
                iv_datatype  TYPE dd03l-datatype
                iv_fieldname TYPE fieldname OPTIONAL
      EXPORTING ev_error     TYPE string
                ev_literal   TYPE string.
ENDCLASS.



CLASS zcl_dyn_meta_ddic IMPLEMENTATION.


  METHOD zif_dyn_table_meta~get_table_meta.
    SELECT SINGLE tabclass, authclass, clidep
      FROM dd02l
      INTO ( @rs_meta-tabclass, @rs_meta-authgrp, @rs_meta-clidep )
      WHERE tabname = @iv_table AND as4local = 'A'.
    IF sy-subrc <> 0.
      rs_meta-exists = abap_false.
      rs_meta-msg    = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_table_missing
                                               iv_v1 = iv_table ).
      RETURN.
    ENDIF.
    rs_meta-exists = abap_true.
  ENDMETHOD.


  METHOD zif_dyn_table_meta~get_key_fields.
    SELECT fieldname, datatype
      FROM dd03l
      INTO TABLE @rt_keys
      WHERE tabname = @iv_table AND as4local = 'A' AND keyflag = 'X'
        AND fieldname NOT LIKE '.%'.
    SORT rt_keys BY fieldname.
  ENDMETHOD.


  METHOD zif_dyn_table_meta~get_struct_descr.
    CLEAR ev_error.
    TRY.
        ro_struct ?= cl_abap_structdescr=>describe_by_name( iv_table ).
      CATCH cx_root INTO DATA(lx).
        CLEAR ro_struct.
        ev_error = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_rowtype_failed
                                           iv_v1 = iv_table
                                           iv_detail = lx->get_text( ) ).
    ENDTRY.
  ENDMETHOD.


  METHOD zif_dyn_table_meta~build_key_where.
    DATA lv_val  TYPE string.
    DATA lv_err  TYPE string.
    DATA lv_lit  TYPE string.
    FIELD-SYMBOLS: <ls_row>   TYPE any,
                   <lv_field> TYPE any.
    CLEAR ev_error.
    rv_where = ''.
    ASSIGN ir_row->* TO <ls_row>.
    IF sy-subrc <> 0.
      ev_error = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_bind_failed
                                         iv_v1 = '-'
                                         iv_v2 = 'build_key_where' ).
      RETURN.
    ENDIF.
    IF it_key IS INITIAL.
      " 调用方没给主键清单：主键为空禁止构造条件（红线 §5.2）
      ev_error = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_no_key_field
                                         iv_detail = 'build_key_where: empty key list' ).
      RETURN.
    ENDIF.
    LOOP AT it_key ASSIGNING FIELD-SYMBOL(<ls_key>).
      ASSIGN COMPONENT <ls_key>-fieldname OF STRUCTURE <ls_row> TO <lv_field>.
      IF sy-subrc <> 0.
        ev_error = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_key_field_missing
                                           iv_v1 = <ls_key>-fieldname ).
        RETURN.
      ENDIF.
      lv_val = <lv_field>.
      build_value_literal( EXPORTING iv_value     = lv_val
                                     iv_datatype  = <ls_key>-datatype
                                     iv_fieldname = <ls_key>-fieldname
                           IMPORTING ev_error     = lv_err
                                     ev_literal   = lv_lit ).
      IF lv_err IS NOT INITIAL.
        ev_error = lv_err.
        RETURN.
      ENDIF.
      IF rv_where IS INITIAL.
        rv_where = |{ <ls_key>-fieldname } = { lv_lit }|.
      ELSE.
        rv_where = |{ rv_where } AND { <ls_key>-fieldname } = { lv_lit }|.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD zif_dyn_table_meta~build_literal.
    CLEAR ev_error.
    rv_literal = ''.
    build_value_literal( EXPORTING iv_value     = iv_value
                                   iv_datatype  = iv_datatype
                         IMPORTING ev_error     = ev_error
                                   ev_literal   = rv_literal ).
  ENDMETHOD.


  METHOD build_value_literal.
    DATA lv_val TYPE string.
    CLEAR: ev_error, ev_literal.
    IF is_charlike_type( iv_datatype ) = abap_true.
      lv_val = iv_value.
      " 定长字符类右对齐去尾随空格（v1 patch_row 语义：CHAR 'AA ' -> 'AA'；
      " NUMC/DATS/TIMS 主键一般无空格）。值里可以有单引号，翻倍转义
      SHIFT lv_val RIGHT DELETING TRAILING space.
      REPLACE ALL OCCURRENCES OF '''' IN lv_val WITH ''''''.
      ev_literal = |'{ lv_val }'|.
      RETURN.
    ENDIF.
    IF is_numeric_type( iv_datatype ) = abap_true.
      lv_val = iv_value.
      CONDENSE lv_val.
      " 816 实测：动态 SQL 的裸数值不接受小数点（"." is not valid here，
      " 解析器在点处断句）——DEC/CURR/QUAN/FLTP 走字符串字面量由数据库
      " 转换；整数型仍裸写
      CASE iv_datatype.
        WHEN 'DEC' OR 'CURR' OR 'QUAN' OR 'FLTP' OR 'DF16_DEC' OR 'DF34_DEC'.
          REPLACE ALL OCCURRENCES OF '''' IN lv_val WITH ''''''.
          ev_literal = |'{ lv_val }'|.
        WHEN OTHERS.
          ev_literal = lv_val.
      ENDCASE.
      RETURN.
    ENDIF.
    " 白名单外（RAW/LRAW/STRG/RSTR/DECF 等）一律拒绝，禁止进动态语句
    ev_error = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_key_type_unsupported
                                       iv_v1 = iv_datatype
                                       iv_detail = iv_fieldname ).
  ENDMETHOD.


  METHOD is_charlike_type.
    CASE iv_datatype.
      WHEN 'CHAR' OR 'NUMC' OR 'DATS' OR 'TIMS' OR 'CLNT'
        OR 'LANG' OR 'UNIT' OR 'CUKY' OR 'LCHR'.
        rv_yes = abap_true.
      WHEN OTHERS.
        rv_yes = abap_false.
    ENDCASE.
  ENDMETHOD.


  METHOD is_numeric_type.
    CASE iv_datatype.
      WHEN 'INT1' OR 'INT2' OR 'INT4' OR 'INT8'
        OR 'DEC' OR 'CURR' OR 'QUAN'
        OR 'FLTP' OR 'DF16_DEC' OR 'DF34_DEC'.
        rv_yes = abap_true.
      WHEN OTHERS.
        rv_yes = abap_false.
    ENDCASE.
  ENDMETHOD.
ENDCLASS.
