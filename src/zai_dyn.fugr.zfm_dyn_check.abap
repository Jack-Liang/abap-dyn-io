FUNCTION zfm_dyn_check.
*"----------------------------------------------------------------------
*"*"Local Interface:
*"  EXPORTING
*"     VALUE(ES_RESULT) TYPE  ZDYN_S_RESULT
*"     VALUE(EV_DATA) TYPE  STRING
*"----------------------------------------------------------------------
  " v2 薄壳：部署自检出口 —— 八项报告（信封 811 + JSON 数组），逻辑
  " 全在 ZCL_DYN_CHECK，FM 签名冻结。新系统部署后第一次调用即冒烟本身
  " （无入参，任意 client 可调；结果明细在 EV_DATA，成败看 ES_RESULT）。
  zcl_dyn_check=>run_full(
    IMPORTING es_result = es_result
              ev_data   = ev_data ).
ENDFUNCTION.
