FUNCTION zfm_abap_run_mem.
*"----------------------------------------------------------------------
*"*"Local Interface:
*"  IMPORTING
*"     VALUE(IV_SOURCE) TYPE  STRING
*"     VALUE(IV_TEST) TYPE  CHAR1 DEFAULT ' '
*"     VALUE(IV_MAXLINE) TYPE  I DEFAULT 500
*"  EXPORTING
*"     VALUE(EV_PROG) TYPE  PROGNAME
*"     VALUE(EV_MSG) TYPE  STRING
*"     VALUE(EV_LINES) TYPE  I
*"     VALUE(EV_OUT) TYPE  STRING
*"----------------------------------------------------------------------
*----------------------------------------------------------------------*
* RFC 薄壳：逻辑全部在 ZCL_ABAP_RUNNER，本函数只负责
*   1) 保持既有的 RFC 签名（签名被 SAP 冻结，不动）
*   2) 把类的返回结构搬到 4 个 EXPORTING
*
* 参数与模式说明见 ZCL_ABAP_RUNNER 类注释。要改行为请改类，
* 不要往这个壳里加逻辑；要加参数则必须删除重建本函数模块。
*----------------------------------------------------------------------*
  DATA: lo_runner TYPE REF TO zcl_abap_runner,
        ls_result TYPE zcl_abap_runner=>ty_result.

  CREATE OBJECT lo_runner.
  ls_result = lo_runner->run(
                iv_source  = iv_source
                iv_test    = iv_test
                iv_maxline = iv_maxline ).

  ev_prog  = ls_result-prog.
  ev_msg   = ls_result-msg.
  ev_lines = ls_result-lines.
  ev_out   = ls_result-out.
ENDFUNCTION.
