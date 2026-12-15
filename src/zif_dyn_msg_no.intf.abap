INTERFACE zif_dyn_msg_no
  PUBLIC.

*----------------------------------------------------------------------*
* 消息类 ZDYN_MSG 的号段常量：消灭代码里的 iv_no = NNN 字面量。
*   号段约定：百位段按工具分（5 写 / 6 查 / 7 跑 / 8 自检），'000' =
*   无号文本错误，538-540 为三入口共用号（审计/字面量/键绑定）：
*     writer 500-537（+共用 538-540）/ query 600-612 / runner 700-712 /
*     check 800-812（仅成功号 811——自检不产生错误号，结果在报告行内）
*   段内按流程顺延：准入 → 解析/预检 → 执行兜底 → 成功态 → 上限红线。
*   531-534 / 611 / 706 / 708 / 711 / 811 为成功态号。
* 号段含义以 zdyn_msg.msag.xml（T100）为准；改号、加号要对 XML 和
* 这里两边一起改，改完跑 ZCL_DYN_MESSAGE 的单测（遍历 T100 全号）。
*----------------------------------------------------------------------*

* writer：动态写表 500-537
  CONSTANTS c_no_table_empty          TYPE symsgno VALUE '500'.
  CONSTANTS c_no_mode_invalid         TYPE symsgno VALUE '501'.
  CONSTANTS c_no_data_empty           TYPE symsgno VALUE '502'.
  CONSTANTS c_no_table_missing        TYPE symsgno VALUE '503'.
  CONSTANTS c_no_not_transp           TYPE symsgno VALUE '504'.
  CONSTANTS c_no_rule_missing         TYPE symsgno VALUE '505'.
  CONSTANTS c_no_rule_off             TYPE symsgno VALUE '506'.
  CONSTANTS c_no_rule_expired         TYPE symsgno VALUE '507'.
  CONSTANTS c_no_tabu_write_missing   TYPE symsgno VALUE '508'.
  CONSTANTS c_no_row_limit            TYPE symsgno VALUE '509'.
  CONSTANTS c_no_json_syntax          TYPE symsgno VALUE '510'.
  CONSTANTS c_no_json_top_scalar      TYPE symsgno VALUE '511'.
  CONSTANTS c_no_json_legacy_fmt      TYPE symsgno VALUE '512'.
  CONSTANTS c_no_json_row_not_object  TYPE symsgno VALUE '513'.
  CONSTANTS c_no_json_row_empty       TYPE symsgno VALUE '514'.
  CONSTANTS c_no_json_nested          TYPE symsgno VALUE '515'.
  CONSTANTS c_no_json_dup_field       TYPE symsgno VALUE '516'.
  CONSTANTS c_no_json_name_empty      TYPE symsgno VALUE '517'.
  CONSTANTS c_no_field_unknown        TYPE symsgno VALUE '518'.
  CONSTANTS c_no_value_rejected       TYPE symsgno VALUE '519'.
  CONSTANTS c_no_key_empty            TYPE symsgno VALUE '520'.
  CONSTANTS c_no_no_key_field         TYPE symsgno VALUE '521'.
  CONSTANTS c_no_bind_failed          TYPE symsgno VALUE '522'.
  CONSTANTS c_no_patch_select_failed  TYPE symsgno VALUE '523'.
  CONSTANTS c_no_patch_row_missing    TYPE symsgno VALUE '524'.
  CONSTANTS c_no_patch_update_failed  TYPE symsgno VALUE '525'.
  CONSTANTS c_no_patch_subrc          TYPE symsgno VALUE '526'.
  CONSTANTS c_no_write_subrc          TYPE symsgno VALUE '527'.
  CONSTANTS c_no_write_runtime        TYPE symsgno VALUE '528'.
  CONSTANTS c_no_rowtype_failed       TYPE symsgno VALUE '529'.
  CONSTANTS c_no_no_data_row          TYPE symsgno VALUE '530'.
  CONSTANTS c_no_ok_dryrun            TYPE symsgno VALUE '531'.
  CONSTANTS c_no_ok_patch             TYPE symsgno VALUE '532'.
  CONSTANTS c_no_ok_partial           TYPE symsgno VALUE '533'.
  CONSTANTS c_no_ok_submitted         TYPE symsgno VALUE '534'.
  CONSTANTS c_no_byte_limit           TYPE symsgno VALUE '535'.
  CONSTANTS c_no_cross_client         TYPE symsgno VALUE '536'.
  CONSTANTS c_no_rules_self_write     TYPE symsgno VALUE '537'.

* audit / meta：工具留痕与动态字面量构造（写路径共用段顺延）
  CONSTANTS c_no_tool_call_logged     TYPE symsgno VALUE '538'.
  CONSTANTS c_no_key_type_unsupported TYPE symsgno VALUE '539'.
  CONSTANTS c_no_key_field_missing    TYPE symsgno VALUE '540'.

* query：动态查询 600-610
  CONSTANTS c_no_q_table_empty        TYPE symsgno VALUE '600'.
  CONSTANTS c_no_q_table_missing      TYPE symsgno VALUE '601'.
  CONSTANTS c_no_q_field_unknown      TYPE symsgno VALUE '602'.
  CONSTANTS c_no_q_subset_failed      TYPE symsgno VALUE '603'.
  CONSTANTS c_no_q_select_failed      TYPE symsgno VALUE '604'.
  CONSTANTS c_no_q_rtti_failed        TYPE symsgno VALUE '605'.
  CONSTANTS c_no_q_fixedvals_partial  TYPE symsgno VALUE '606'.
  CONSTANTS c_no_q_not_whitelisted    TYPE symsgno VALUE '607'.
  CONSTANTS c_no_q_blacklisted        TYPE symsgno VALUE '608'.
  CONSTANTS c_no_q_tabu_read_missing  TYPE symsgno VALUE '609'.
  CONSTANTS c_no_q_rules_self_query   TYPE symsgno VALUE '610'.
  CONSTANTS c_no_q_ok                 TYPE symsgno VALUE '611'.
  CONSTANTS c_no_q_not_transp         TYPE symsgno VALUE '612'.

* runner：内存执行 700-711
  CONSTANTS c_no_r_source_empty       TYPE symsgno VALUE '700'.
  CONSTANTS c_no_r_s_develop_missing  TYPE symsgno VALUE '701'.
  CONSTANTS c_no_r_wrapper_rejected   TYPE symsgno VALUE '702'.
  CONSTANTS c_no_r_no_statement       TYPE symsgno VALUE '703'.
  CONSTANTS c_no_r_too_long           TYPE symsgno VALUE '704'.
  CONSTANTS c_no_r_syntax_error       TYPE symsgno VALUE '705'.
  CONSTANTS c_no_r_check_passed       TYPE symsgno VALUE '706'.
  CONSTANTS c_no_r_generate_failed    TYPE symsgno VALUE '707'.
  CONSTANTS c_no_r_compiled           TYPE symsgno VALUE '708'.
  CONSTANTS c_no_r_pool_missing       TYPE symsgno VALUE '709'.
  CONSTANTS c_no_r_runtime_error      TYPE symsgno VALUE '710'.
  CONSTANTS c_no_r_executed           TYPE symsgno VALUE '711'.
  CONSTANTS c_no_r_runmode_invalid    TYPE symsgno VALUE '712'.

* check：部署自检 800-812（预留段，段内顺延）
  CONSTANTS c_no_c_ok                 TYPE symsgno VALUE '811'.

ENDINTERFACE.
