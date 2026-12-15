CLASS zcl_dyn_insert DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
*----------------------------------------------------------------------*
* 写策略：INSERT —— 批量 `INSERT (iv_table) FROM TABLE ... ACCEPTING
* DUPLICATE KEYS`。
*   subrc 语义固化：ACCEPTING DUPLICATE KEYS 下重复键静默跳过，
*   sy-subrc 恒为 0（"重复键跳过"在本类即 0，无 subrc=4 分支）。
*   行级防御（编排器已预校验，此处理论不可达）：字段不存在（518）/
*   值转换失败（519）逐行进 et_row_errors，全量收集后不执行任何 SQL
*   （D8：有错全不写）。
*   MANDT：行结构存在 MANDT 组件且行内未给时兜底 sy-mandt；显式传
*   其他 client 由编排器拒绝（536）。
*   不做 COMMIT / ROLLBACK —— 事务决策在编排器。
*----------------------------------------------------------------------*
    INTERFACES zif_dyn_write_mode.

    " 行转换公开以便测试直驱（先例：RULE_DB match_rules）
    METHODS build_rows
      IMPORTING iv_table       TYPE tabname
                it_rows        TYPE zif_dyn_row_source=>tt_rows
                io_struct      TYPE REF TO cl_abap_structdescr
      EXPORTING ev_error       TYPE string
                et_row_errors  TYPE zdyn_t_row_error
                er_table       TYPE REF TO data.

  PRIVATE SECTION.
    METHODS bind_table
      IMPORTING io_struct      TYPE REF TO cl_abap_structdescr
      EXPORTING ev_error       TYPE string
                er_table       TYPE REF TO data.
ENDCLASS.



CLASS zcl_dyn_insert IMPLEMENTATION.


  METHOD zif_dyn_write_mode~execute.
    DATA lr_tab TYPE REF TO data.
    DATA lx_err TYPE REF TO cx_root.
    FIELD-SYMBOLS <lt_tab> TYPE STANDARD TABLE.
    CLEAR: ev_error, et_row_errors.
    build_rows( EXPORTING iv_table      = iv_table
                          it_rows       = it_rows
                          io_struct     = io_struct
                IMPORTING ev_error      = ev_error
                          et_row_errors = et_row_errors
                          er_table      = lr_tab ).
    IF ev_error IS NOT INITIAL OR et_row_errors IS NOT INITIAL.
      RETURN.               " 有错全不写（D8）：SQL 不执行
    ENDIF.
    ASSIGN lr_tab->* TO <lt_tab>.
    IF lines( <lt_tab> ) = 0.
      RETURN.               " 无有效行（编排器已预校验 530，防御分支）
    ENDIF.
    TRY.
        INSERT (iv_table) FROM TABLE <lt_tab> ACCEPTING DUPLICATE KEYS.
      CATCH cx_root INTO lx_err.
        ev_error = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_write_runtime
                                           iv_v1 = iv_table
                                           iv_detail = lx_err->get_text( ) ).
        RETURN.
    ENDTRY.
    rv_subrc = sy-subrc.    " ACCEPTING DUPLICATE KEYS：恒 0
  ENDMETHOD.


  METHOD build_rows.
    DATA lr_line TYPE REF TO data.
    DATA lx_err  TYPE REF TO cx_root.
    DATA lv_row_ok TYPE abap_bool.
    FIELD-SYMBOLS: <lt_tab>   TYPE STANDARD TABLE,
                   <ls_line>  TYPE any,
                   <lv_field> TYPE any,
                   <ls_row>   TYPE zif_dyn_row_source=>ty_row,
                   <ls_pair>  TYPE zif_dyn_row_source=>ty_pair.
    CLEAR: ev_error, et_row_errors.
    bind_table( EXPORTING io_struct = io_struct
                IMPORTING ev_error  = ev_error
                          er_table  = er_table ).
    IF ev_error IS NOT INITIAL.
      RETURN.
    ENDIF.
    ASSIGN er_table->* TO <lt_tab>.
    LOOP AT it_rows ASSIGNING <ls_row>.
      DATA(lv_row_no) = sy-tabix.
      lv_row_ok = abap_true.
      CREATE DATA lr_line TYPE HANDLE io_struct.
      ASSIGN lr_line->* TO <ls_line>.
      LOOP AT <ls_row>-pairs ASSIGNING <ls_pair>.
        ASSIGN COMPONENT <ls_pair>-name OF STRUCTURE <ls_line> TO <lv_field>.
        IF sy-subrc <> 0.
          APPEND VALUE #( row    = lv_row_no
                          msg_no = zif_dyn_msg_no=>c_no_field_unknown
                          message = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_field_unknown
                                                            iv_v1 = lv_row_no
                                                            iv_v2 = iv_table
                                                            iv_v3 = <ls_pair>-name ) )
                 TO et_row_errors.
          lv_row_ok = abap_false.
          EXIT.
        ENDIF.
        TRY.
            <lv_field> = <ls_pair>-value.
          CATCH cx_root INTO lx_err.
            APPEND VALUE #( row    = lv_row_no
                            msg_no = zif_dyn_msg_no=>c_no_value_rejected
                            message = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_value_rejected
                                                              iv_v1 = lv_row_no
                                                              iv_v2 = <ls_pair>-name
                                                              iv_v3 = <ls_pair>-value ) )
                   TO et_row_errors.
            lv_row_ok = abap_false.
            EXIT.
        ENDTRY.
      ENDLOOP.
      IF lv_row_ok = abap_true.
*       MANDT 兜底：行结构含 MANDT 且行内未给时填 sy-mandt
        ASSIGN COMPONENT 'MANDT' OF STRUCTURE <ls_line> TO <lv_field>.
        IF sy-subrc = 0 AND <lv_field> IS INITIAL.
          <lv_field> = sy-mandt.
        ENDIF.
        APPEND <ls_line> TO <lt_tab>.
      ENDIF.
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
