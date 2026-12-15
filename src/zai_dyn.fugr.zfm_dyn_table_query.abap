FUNCTION zfm_dyn_table_query.
*"----------------------------------------------------------------------
*"*"Local Interface:
*"  IMPORTING
*"     VALUE(IV_TABLE) TYPE  TABNAME
*"     VALUE(IV_NO_DATA) TYPE  ABAP_BOOLEAN DEFAULT ABAP_FALSE
*"     VALUE(IV_ROWSKIPS) TYPE  I DEFAULT 0
*"     VALUE(IV_ROWCOUNT) TYPE  I DEFAULT 0
*"     VALUE(IV_WHERE) TYPE  STRING OPTIONAL
*"     VALUE(IT_FIELDNAMES) TYPE  ZDYN_T_FIELDNAME OPTIONAL
*"  EXPORTING
*"     VALUE(ES_RESULT) TYPE  ZDYN_S_RESULT
*"     VALUE(EV_DATA) TYPE  STRING
*"     VALUE(ET_FIELDS) TYPE  ZDYN_T_FIELD_META
*"----------------------------------------------------------------------
  " v2 薄壳：OPTIONS 多行拼接升级为 IV_WHERE 单片段（D4）；FIELDS 拆
  " 输入/输出；错误走信封（废 ERROR-JSON）
  DATA lo_query TYPE REF TO zcl_dyn_table_query.
  lo_query = zcl_dyn_table_query=>create( ).
  lo_query->query( EXPORTING iv_table      = iv_table
                             iv_no_data    = iv_no_data
                             iv_rowskips   = iv_rowskips
                             iv_rowcount   = iv_rowcount
                             iv_where      = iv_where
                             it_fieldnames = it_fieldnames
                   IMPORTING es_result     = es_result
                             ev_data       = ev_data
                             et_fields     = et_fields ).
ENDFUNCTION.
