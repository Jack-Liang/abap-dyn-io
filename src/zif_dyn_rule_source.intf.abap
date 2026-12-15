INTERFACE zif_dyn_rule_source
  PUBLIC.

*----------------------------------------------------------------------*
* 访问规则表 ZDYN_TAB_RULES 的抽象（写白名单 + 查询白/黑名单）。
* 实现类 ZCL_DYN_RULE_DB（阶段 3）；测试替身按本接口伪造。
* query 侧语义：TABNAME 支持 CP 通配（如 PA*）；先判黑名单
* （QUERY_DENY='X'，优先于白名单），再判白名单（QUERY_ALLOW='X'）；
* 没有任何启用的查询白名单行时全部拒绝（清空 = 关闸）。
* 自引用排除双向：ZDYN_TAB_RULES 自身不可写（537）/ 不可查（610），
* 在本层拒绝，编排器不再重复判断。
*----------------------------------------------------------------------*
  TYPES: BEGIN OF ty_write_rule,
           exist       TYPE abap_bool,
           write_allow TYPE abap_bool,
           max_row     TYPE i,
           valid_until TYPE d,
         END OF ty_write_rule.

*   写侧原始行：存在性 / 放行标志 / 行数上限 / 过期日的解释（505-507）
*   由编排器按上下文做，本方法只负责取数。
*   自引用硬拒绝：iv_table = ZDYN_TAB_RULES 自身时 ev_no = 537 且
*   rs_rule 不填 —— 编排器见到 ev_no <> '000' 必须短路，不再解释行。
  METHODS get_write_rule
    IMPORTING iv_table       TYPE tabname
    EXPORTING ev_no          TYPE symsgno
    RETURNING VALUE(rs_rule) TYPE ty_write_rule.

*   查侧准入判定（通配 + 黑白名单 + 自引用排除一步完成）：
*   放行 rv_allowed = X；拒绝时 ev_no = 607 / 608 / 610（文本由编排器
*   经 ZDYN_MSG 渲染），放行时 ev_no = '000'
  METHODS check_query_allowed
    IMPORTING iv_table          TYPE tabname
    EXPORTING ev_no             TYPE symsgno
    RETURNING VALUE(rv_allowed) TYPE abap_bool.

*   查询单表行数上限（QUERY_MAX_ROW，0 = 默认 100000，只降不升）
  METHODS get_query_max
    IMPORTING iv_table       TYPE tabname
    RETURNING VALUE(rv_max)  TYPE i.

ENDINTERFACE.
