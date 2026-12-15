FUNCTION zfm_dyn_table_write.
*"----------------------------------------------------------------------
*"*"Local Interface:
*"  IMPORTING
*"     VALUE(IV_TABLE) TYPE  TABNAME
*"     VALUE(IV_MODE) TYPE  CHAR1 DEFAULT 'M'
*"     VALUE(IV_DATA) TYPE  STRING
*"     VALUE(IV_COMMIT) TYPE  ABAP_BOOLEAN DEFAULT ABAP_TRUE
*"     VALUE(IV_DRYRUN) TYPE  ABAP_BOOLEAN DEFAULT ABAP_FALSE
*"  EXPORTING
*"     VALUE(ES_RESULT) TYPE  ZDYN_S_RESULT
*"     VALUE(ET_ERRORS) TYPE  ZDYN_T_ROW_ERROR
*"----------------------------------------------------------------------
  " v2 薄壳（D3/D4）：组装 + 一行调编排器 + 信封搬运；逻辑全在
  " ZCL_DYN_TABLE_WRITE，FM 签名冻结
  DATA lo_writer TYPE REF TO zcl_dyn_table_write.
  lo_writer = zcl_dyn_table_write=>create( ).
  lo_writer->write( EXPORTING iv_table  = iv_table
                              iv_mode   = iv_mode
                              iv_data   = iv_data
                              iv_commit = iv_commit
                              iv_dryrun = iv_dryrun
                    IMPORTING es_result = es_result
                              et_errors = et_errors ).
ENDFUNCTION.
