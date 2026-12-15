CLASS zcl_dyn_delete DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
*----------------------------------------------------------------------*
* 写策略：DELETE —— 批量 DELETE (iv_table) FROM TABLE（按行主键删除）
*   行装配共享在 ZCL_DYN_ROW_BINDER（评审 2026-12-15 P2），本类只
*   保留 DELETE 语句与 subrc 解释。
*   subrc 语义固化：0 = 全部行删除；4 = 至少一行目标行不存在
*   （按行主键匹配，未命中的行保持库中原值），编排器据此出 533。
*   行集合只需给主键字段，其余字段的值不参与匹配。
*   行级错误全量收集后不执行任何 SQL（D8：有错全不写）。
*   MANDT：行结构存在 MANDT 组件且行内未给时兜底 sy-mandt；显式传
*   其他 client 由编排器拒绝（536）。
*   不做 COMMIT / ROLLBACK —— 事务决策在编排器。
*----------------------------------------------------------------------*
    INTERFACES zif_dyn_write_mode.
ENDCLASS.



CLASS zcl_dyn_delete IMPLEMENTATION.


  METHOD zif_dyn_write_mode~execute.
    DATA lr_tab TYPE REF TO data.
    DATA lx_err TYPE REF TO cx_root.
    FIELD-SYMBOLS <lt_tab> TYPE STANDARD TABLE.
    CLEAR: ev_error, et_row_errors.
    zcl_dyn_row_binder=>build_rows( EXPORTING iv_table      = iv_table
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
        DELETE (iv_table) FROM TABLE <lt_tab>.
      CATCH cx_root INTO lx_err.
        ev_error = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_write_runtime
                                           iv_v1 = iv_table
                                           iv_detail = lx_err->get_text( ) ).
        RETURN.
    ENDTRY.
    rv_subrc = sy-subrc.
  ENDMETHOD.
ENDCLASS.

