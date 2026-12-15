INTERFACE zif_dyn_write_mode
  PUBLIC.

*----------------------------------------------------------------------*
* 写策略的抽象：INSERT / UPDATE / DELETE / MODIFY / PATCH 五种写行为
* 各自实现本接口（ZCL_DYN_INSERT / _UPDATE / _DELETE / _MODIFY /
* _PATCH，阶段 4），编排器按模式 CASE 造对象，不做配置表。
*   it_rows（zif_dyn_row_source=>tt_rows）即"给定字段集"来源：整行写
*   （I/U/D/M）没传的字段按初始值落库；PATCH 只改行对象里给过的字段。
*   只执行 SQL 与 subrc 解释，不做 COMMIT / ROLLBACK——事务决策在编排器
*   （有错全量收集后短路，无错才提交，见 D8）。
*   行级错误（字段不存在 518 / 转换失败 519 / PATCH 缺行 524 等）进
*   et_row_errors（全量收集，不中断；文本经 ZCL_DYN_MESSAGE，号经
*   zif_dyn_msg_no）。et_row_errors 非空时：批量策略不执行任何 SQL
*   （有错全不写），PATCH 已尽力写的行由编排器决定回滚。
*   ev_error 只承载无法定位到行的致命错误（行类型构造 529 等）。
*   rv_subrc 语义沿用动态 SQL：0 = 全部处理；4 = 部分行未处理
*   （UPDATE/DELETE = 目标行不存在；INSERT 因 ACCEPTING DUPLICATE
*   KEYS 恒为 0），编排器据此出 533。
*----------------------------------------------------------------------*
  METHODS execute
    IMPORTING iv_table        TYPE tabname
              it_rows         TYPE zif_dyn_row_source=>tt_rows
              io_struct       TYPE REF TO cl_abap_structdescr
              it_key          TYPE zif_dyn_table_meta=>tt_key_fields
    EXPORTING ev_error        TYPE string
              et_row_errors   TYPE zdyn_t_row_error
    RETURNING VALUE(rv_subrc) TYPE i.

ENDINTERFACE.
