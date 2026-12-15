CLASS zcl_dyn_row_binder DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
*----------------------------------------------------------------------*
* 行集合 -> 目标表行/内表的共享装配（静态工具类，先例：ZCL_DYN_MESSAGE）。
*   装配红线（评审 2026-12-15 P2 收敛）：ASSIGN COMPONENT + 赋值转换 +
*   MANDT 兜底 + 行错误 518/519 全量收集，原在 INSERT/_UPDATE/_DELETE/
*   _MODIFY/_PATCH 五份复制，收敛到本类后策略只保留各自的 SQL 语句。
*   bind_row  : 单行装配（PATCH 的行载体；失败给 ev_row_error，
*               er_line 可能半成品，调用方见错即弃）
*   build_rows: 批量装配（I/U/D/M 的内表载体；坏行进 et_row_errors
*               不进表，D8 有错全不写的 SQL 短路由策略执行）
*   ev_error  只承载表类型构造失败的致命错误（529）。
*   不碰 SQL / COMMIT / ROLLBACK —— 执行与事务决策在策略/编排器。
*   纯内存逻辑，本地测试类直驱（本地结构，零 DDIC 依赖）。
*----------------------------------------------------------------------*
    CLASS-METHODS bind_row
      IMPORTING is_row       TYPE zif_dyn_row_source=>ty_row
                io_struct    TYPE REF TO cl_abap_structdescr
                iv_table     TYPE tabname
                iv_row_no    TYPE i
      EXPORTING ev_row_error TYPE zdyn_s_row_error
                er_line      TYPE REF TO data.

    CLASS-METHODS build_rows
      IMPORTING iv_table       TYPE tabname
                it_rows        TYPE zif_dyn_row_source=>tt_rows
                io_struct      TYPE REF TO cl_abap_structdescr
      EXPORTING ev_error       TYPE string
                et_row_errors  TYPE zdyn_t_row_error
                er_table       TYPE REF TO data.

  PRIVATE SECTION.
    CLASS-METHODS bind_table
      IMPORTING io_struct      TYPE REF TO cl_abap_structdescr
      EXPORTING ev_error       TYPE string
                er_table       TYPE REF TO data.
ENDCLASS.



CLASS zcl_dyn_row_binder IMPLEMENTATION.


  METHOD bind_row.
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


  METHOD build_rows.
    DATA ls_rerr TYPE zdyn_s_row_error.
    DATA lr_line TYPE REF TO data.
    FIELD-SYMBOLS: <lt_tab>  TYPE STANDARD TABLE,
                   <ls_line> TYPE any.
    CLEAR: ev_error, et_row_errors.
    bind_table( EXPORTING io_struct = io_struct
                IMPORTING ev_error  = ev_error
                          er_table  = er_table ).
    IF ev_error IS NOT INITIAL.
      RETURN.
    ENDIF.
    ASSIGN er_table->* TO <lt_tab>.
    LOOP AT it_rows ASSIGNING FIELD-SYMBOL(<ls_row>).
      DATA(lv_row_no) = sy-tabix.
      CLEAR: ls_rerr, lr_line.
      bind_row( EXPORTING is_row       = <ls_row>
                          io_struct    = io_struct
                          iv_table     = iv_table
                          iv_row_no    = lv_row_no
                IMPORTING ev_row_error = ls_rerr
                          er_line      = lr_line ).
      IF ls_rerr IS NOT INITIAL.
        APPEND ls_rerr TO et_row_errors.
        CONTINUE.             " 坏行不进表，其余行照常装配
      ENDIF.
      ASSIGN lr_line->* TO <ls_line>.
      APPEND <ls_line> TO <lt_tab>.
    ENDLOOP.
  ENDMETHOD.


  METHOD bind_table.
    DATA lo_table TYPE REF TO cl_abap_tabledescr.
    DATA lx_err   TYPE REF TO cx_root.
    TRY.
        lo_table = cl_abap_tabledescr=>create( p_line_type  = io_struct
                                               p_table_kind = cl_abap_tabledescr=>tablekind_std ).
        CREATE DATA er_table TYPE HANDLE lo_table.
      CATCH cx_root INTO lx_err.
        ev_error = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_rowtype_failed
                                           iv_v1 = '-'
                                           iv_detail = lx_err->get_text( ) ).
    ENDTRY.
  ENDMETHOD.
ENDCLASS.
