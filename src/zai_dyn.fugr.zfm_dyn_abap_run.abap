FUNCTION zfm_dyn_abap_run.
*"----------------------------------------------------------------------
*"*"Local Interface:
*"  IMPORTING
*"     VALUE(IV_SOURCE) TYPE  STRING
*"     VALUE(IV_RUNMODE) TYPE  CHAR3 DEFAULT 'RUN'
*"     VALUE(IV_MAXLINE) TYPE  I DEFAULT 500
*"  EXPORTING
*"     VALUE(ES_RESULT) TYPE  ZDYN_S_RESULT
*"     VALUE(EV_PROG) TYPE  PROGNAME
*"     VALUE(EV_OUT) TYPE  STRING
*"----------------------------------------------------------------------
  " v2 薄壳：IV_TEST 三态升级为 IV_RUNMODE RUN/GEN/CHK（D4）
  DATA lo_run TYPE REF TO zcl_dyn_abap_run.
  lo_run = zcl_dyn_abap_run=>create( ).
  lo_run->run( EXPORTING iv_source  = iv_source
                         iv_runmode = iv_runmode
                         iv_maxline = iv_maxline
               IMPORTING es_result  = es_result
                         ev_prog    = ev_prog
                         ev_out     = ev_out ).
ENDFUNCTION.
