FUNCTION zfm_dyn_table_write.
*"----------------------------------------------------------------------
*"*"Local Interface:
*"  IMPORTING
*"     VALUE(IV_TABLE) TYPE  TABNAME
*"     VALUE(IV_MODE) TYPE  CHAR1 DEFAULT 'M'
*"     VALUE(IV_DATA) TYPE  STRING
*"     VALUE(IV_COMMIT) TYPE  CHAR1 DEFAULT 'X'
*"     VALUE(IV_TEST) TYPE  CHAR1 DEFAULT ' '
*"  EXPORTING
*"     VALUE(EV_COUNT) TYPE  I
*"     VALUE(EV_MSG) TYPE  STRING
*"  TABLES
*"      ET_RETURN TYPE  BAPIRET2_T
*"----------------------------------------------------------------------
*----------------------------------------------------------------------*
* RFC 薄壳：逻辑全部在 ZCL_DYN_TABLE_WRITER，本函数只负责
*   1) 保持既有的 RFC 签名（签名被 SAP 冻结，不动）
*   2) 把类的返回结构搬到 EXPORTING / BAPIRET2_T
*
* 参数与模式说明见 ZCL_DYN_TABLE_WRITER 类注释。要改行为请改类，
* 不要往这个壳里加逻辑；要加参数则必须删除重建本函数模块。
*----------------------------------------------------------------------*
  DATA: lo_writer TYPE REF TO zcl_dyn_table_writer,
        ls_result TYPE zcl_dyn_table_writer=>ty_result,
        ls_ret    TYPE bapiret2.

  CREATE OBJECT lo_writer.
  ls_result = lo_writer->write(
                iv_table  = iv_table
                iv_mode   = iv_mode
                iv_data   = iv_data
                iv_commit = iv_commit
                iv_test   = iv_test ).

  ev_count = ls_result-count.
  ev_msg   = ls_result-msg.

  IF ls_result-msg CP 'OK:*'.
    ls_ret-type    = 'S'.
    ls_ret-id      = 'ZAI'.
    ls_ret-number  = '001'.
    ls_ret-message = ls_result-msg.
    APPEND ls_ret TO et_return.
  ENDIF.
ENDFUNCTION.
