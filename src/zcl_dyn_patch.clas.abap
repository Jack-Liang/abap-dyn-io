CLASS zcl_dyn_patch DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
*----------------------------------------------------------------------*
* 写策略：PATCH（P 模式，D8 重设计）——逐行
*   `UPDATE (iv_table) SET (传入字段) WHERE (主键)` 直写，
*   不再读-合并-写（v1 patch_row 的 SELECT SINGLE 原行逻辑废弃）。
*   SET 值一律经 META 的 build_literal（转义红线），字段型别自 RTTI
*   组件型别映射（字面量构造只需 字符/数值/白名单外 三分类，CURR/QUAN
*   等 p 型统一按 DEC 裸写，语义等价）；WHERE 经 META 的 build_key_where。
*   主键字段从 SET 中排除（键列不可 SET，只进 WHERE）——a4h 冒烟实测
*   把 MANDT 放进 SET 会触发动态 SQL 语义错误（528）。
*   目标行不存在（UPDATE ... WHERE 未命中，sy-subrc=4）-> 行错误 524
*   进收集器，其余行照写（是否有错全回滚由编排器决定）。
*   META 经构造函数注入（测试用 META 替身）。
*   不做 COMMIT / ROLLBACK —— 事务决策在编排器。
*----------------------------------------------------------------------*
    INTERFACES zif_dyn_write_mode.

    METHODS constructor
      IMPORTING io_meta TYPE REF TO zif_dyn_table_meta.

    " 以下两个构造方法公开以便测试直驱（先例：RULE_DB match_rules）
    METHODS build_set_clause
      IMPORTING iv_table  TYPE tabname
                it_pairs  TYPE zif_dyn_row_source=>tt_pairs
                it_key    TYPE zif_dyn_table_meta=>tt_key_fields
                io_struct TYPE REF TO cl_abap_structdescr
      EXPORTING ev_error  TYPE string
                et_set    TYPE string_table.

    METHODS build_row_where
      IMPORTING ir_row   TYPE REF TO data
                it_key   TYPE zif_dyn_table_meta=>tt_key_fields
      EXPORTING ev_error TYPE string
                ev_where TYPE string.

  PRIVATE SECTION.
    DATA mo_meta TYPE REF TO zif_dyn_table_meta.

    METHODS datatype_from_struct
      IMPORTING io_struct    TYPE REF TO cl_abap_structdescr
                iv_table     TYPE tabname
                iv_name      TYPE fieldname
      EXPORTING ev_error     TYPE string
                ev_datatype  TYPE dd03l-datatype.

    METHODS build_line
      IMPORTING is_row       TYPE zif_dyn_row_source=>ty_row
                io_struct    TYPE REF TO cl_abap_structdescr
                iv_table     TYPE tabname
                iv_row_no    TYPE i
      EXPORTING ev_row_error TYPE zdyn_s_row_error
                er_line      TYPE REF TO data.
ENDCLASS.



CLASS zcl_dyn_patch IMPLEMENTATION.


  METHOD constructor.
    mo_meta = io_meta.
  ENDMETHOD.


  METHOD zif_dyn_write_mode~execute.
    DATA: lv_err   TYPE string,
          lv_where TYPE string,
          lt_set   TYPE string_table,
          lr_line  TYPE REF TO data,
          ls_rerr  TYPE zdyn_s_row_error.
    CLEAR: ev_error, et_row_errors.
    LOOP AT it_rows ASSIGNING FIELD-SYMBOL(<ls_row>).
      DATA(lv_row_no) = sy-tabix.
      CLEAR: lv_err, lv_where, lt_set, ls_rerr.
      build_line( EXPORTING is_row       = <ls_row>
                            io_struct    = io_struct
                            iv_table     = iv_table
                            iv_row_no    = lv_row_no
                  IMPORTING ev_row_error = ls_rerr
                            er_line      = lr_line ).
      IF ls_rerr IS NOT INITIAL.
        APPEND ls_rerr TO et_row_errors.
        CONTINUE.
      ENDIF.
      build_row_where( EXPORTING ir_row   = lr_line
                                 it_key   = it_key
                       IMPORTING ev_error = lv_err
                                 ev_where = lv_where ).
      IF lv_err IS NOT INITIAL.
        APPEND VALUE #( row = lv_row_no msg_no = '000' message = lv_err ) TO et_row_errors.
        CONTINUE.
      ENDIF.
      build_set_clause( EXPORTING iv_table  = iv_table
                                  it_pairs  = <ls_row>-pairs
                                  it_key    = it_key
                                  io_struct = io_struct
                        IMPORTING ev_error  = lv_err
                                  et_set    = lt_set ).
      IF lv_err IS NOT INITIAL.
        APPEND VALUE #( row = lv_row_no msg_no = '000' message = lv_err ) TO et_row_errors.
        CONTINUE.
      ENDIF.
      TRY.
          UPDATE (iv_table) SET (lt_set) WHERE (lv_where).
        CATCH cx_root INTO DATA(lx).
          APPEND VALUE #( row    = lv_row_no
                          msg_no = zif_dyn_msg_no=>c_no_write_runtime
                          message = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_write_runtime
                                                            iv_v1 = iv_table
                                                            iv_detail = lx->get_text( ) ) )
                 TO et_row_errors.
          CONTINUE.
      ENDTRY.
      IF sy-subrc <> 0.
        " 目标行不存在（WHERE 未命中）-> 行错误 524，其余行照写
        APPEND VALUE #( row    = lv_row_no
                        msg_no = zif_dyn_msg_no=>c_no_patch_row_missing
                        message = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_patch_row_missing
                                                          iv_v1 = lv_row_no
                                                          iv_v2 = iv_table
                                                          iv_detail = lv_where ) )
               TO et_row_errors.
      ENDIF.
    ENDLOOP.
    rv_subrc = COND i( WHEN et_row_errors IS NOT INITIAL THEN 4 ELSE 0 ).
  ENDMETHOD.


  METHOD build_set_clause.
    DATA lv_dt   TYPE dd03l-datatype.
    DATA lv_err  TYPE string.
    DATA lv_lit  TYPE string.
    DATA lv_idx  TYPE i.
    CLEAR: ev_error, et_set.
    " 本地计数器：sy-tabix 会被行内的方法调用冲掉，不能用于"是否首项"
    LOOP AT it_pairs ASSIGNING FIELD-SYMBOL(<ls_pair>).
      " 主键字段不可 UPDATE SET（动态 SQL 语义错误）——键值只进 WHERE
      READ TABLE it_key WITH KEY fieldname = <ls_pair>-name TRANSPORTING NO FIELDS.
      IF sy-subrc = 0.
        CONTINUE.
      ENDIF.
      lv_idx = lv_idx + 1.
      datatype_from_struct( EXPORTING io_struct   = io_struct
                                      iv_table     = iv_table
                                      iv_name      = CONV fieldname( <ls_pair>-name )
                            IMPORTING ev_error    = lv_err
                                      ev_datatype = lv_dt ).
      IF lv_err IS NOT INITIAL.
        ev_error = lv_err.
        RETURN.
      ENDIF.
      lv_lit = mo_meta->build_literal( EXPORTING iv_value    = <ls_pair>-value
                                                 iv_datatype = lv_dt
                                       IMPORTING ev_error    = lv_err ).
      IF lv_err IS NOT INITIAL.
        ev_error = lv_err.
        RETURN.
      ENDIF.
      " 动态 SET 令牌表：每行一个 "字段 = 字面量"，后续行带前导逗号
      IF lv_idx = 1.
        APPEND |{ <ls_pair>-name } = { lv_lit }| TO et_set.
      ELSE.
        APPEND |, { <ls_pair>-name } = { lv_lit }| TO et_set.
      ENDIF.
    ENDLOOP.
    IF et_set IS INITIAL.
      " 行对象没有任何字段（编排器已预校验 514，防御分支）
      ev_error = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_json_row_empty
                                         iv_v1 = '-' ).
    ENDIF.
  ENDMETHOD.


  METHOD build_row_where.
    CLEAR ev_error.
    ev_where = mo_meta->build_key_where( EXPORTING it_key   = it_key
                                                   ir_row   = ir_row
                                         IMPORTING ev_error = ev_error ).
  ENDMETHOD.


  METHOD datatype_from_struct.
    " RTTI 组件型别 -> DDIC 型别映射：字面量构造只需三分类（字符/数值/
    " 白名单外）。DDIC 精确型别（CURR/QUAN 等 p 型）统一映射 DEC，
    " 字面量语义等价
    READ TABLE io_struct->get_components( ) INTO DATA(ls_comp)
         WITH KEY name = iv_name.
    IF sy-subrc <> 0.
      ev_error = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_field_unknown
                                         iv_v1 = '-'
                                         iv_v2 = iv_table
                                         iv_v3 = iv_name ).
      RETURN.
    ENDIF.
    " get_components 返回 abap_component：型别在 type（RTTI 描述符引用）
    " 的 type_kind 上，需解引用
    CASE ls_comp-type->type_kind.
      WHEN 'C'. ev_datatype = 'CHAR'.
      WHEN 'N'. ev_datatype = 'NUMC'.
      WHEN 'D'. ev_datatype = 'DATS'.
      WHEN 'T'. ev_datatype = 'TIMS'.
      WHEN 'I'. ev_datatype = 'INT4'.
      WHEN 'b'. ev_datatype = 'INT1'.
      WHEN 's'. ev_datatype = 'INT2'.
      WHEN '8'. ev_datatype = 'INT8'.
      WHEN 'P'. ev_datatype = 'DEC'.
      WHEN 'F'. ev_datatype = 'FLTP'.
      WHEN OTHERS.
        " g/x/y 等直传：build_literal 白名单外 -> 539 拒绝
        ev_datatype = ls_comp-type->type_kind.
    ENDCASE.
  ENDMETHOD.


  METHOD build_line.
    DATA lx_err TYPE REF TO cx_root.
    FIELD-SYMBOLS: <ls_line>  TYPE any,
                   <lv_field> TYPE any,
                   <ls_pair>  TYPE zif_dyn_row_source=>ty_pair.
    CLEAR ev_row_error.
    CREATE DATA er_line TYPE HANDLE io_struct.
    ASSIGN er_line->* TO <ls_line>.
    IF sy-subrc <> 0.
      ev_row_error = VALUE #( row    = iv_row_no
                              msg_no = zif_dyn_msg_no=>c_no_bind_failed
                              message = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_bind_failed
                                                                iv_v1 = iv_row_no
                                                                iv_v2 = iv_table ) ).
      RETURN.
    ENDIF.
    LOOP AT is_row-pairs ASSIGNING <ls_pair>.
      ASSIGN COMPONENT <ls_pair>-name OF STRUCTURE <ls_line> TO <lv_field>.
      IF sy-subrc <> 0.
        ev_row_error = VALUE #( row    = iv_row_no
                                msg_no = zif_dyn_msg_no=>c_no_field_unknown
                                message = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_field_unknown
                                                                  iv_v1 = iv_row_no
                                                                  iv_v2 = iv_table
                                                                  iv_v3 = <ls_pair>-name ) ).
        RETURN.
      ENDIF.
      TRY.
          <lv_field> = <ls_pair>-value.
        CATCH cx_root INTO lx_err.
          ev_row_error = VALUE #( row    = iv_row_no
                                  msg_no = zif_dyn_msg_no=>c_no_value_rejected
                                  message = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_value_rejected
                                                                    iv_v1 = iv_row_no
                                                                    iv_v2 = <ls_pair>-name
                                                                    iv_v3 = <ls_pair>-value ) ).
          RETURN.
      ENDTRY.
    ENDLOOP.
*   MANDT 兜底：行结构含 MANDT 且行内未给时填 sy-mandt（WHERE 需要）
    ASSIGN COMPONENT 'MANDT' OF STRUCTURE <ls_line> TO <lv_field>.
    IF sy-subrc = 0 AND <lv_field> IS INITIAL.
      <lv_field> = sy-mandt.
    ENDIF.
  ENDMETHOD.
ENDCLASS.
