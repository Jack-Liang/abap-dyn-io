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
*   rv_subrc 语义沿用动态 SQL：0 = 全部处理；4 = 部分行未处理
*   （INSERT = 重复键跳过 / UPDATE = 目标行不存在），编排器据此出 533。
*   运行期错误不抛异常，放 ev_error（消息 527/528 号段）并返回。
*----------------------------------------------------------------------*
  METHODS execute
    IMPORTING iv_table        TYPE tabname
              it_rows         TYPE zif_dyn_row_source=>tt_rows
              io_struct       TYPE REF TO cl_abap_structdescr
              it_key          TYPE zif_dyn_table_meta=>tt_key_fields
    EXPORTING ev_error        TYPE string
    RETURNING VALUE(rv_subrc) TYPE i.

ENDINTERFACE.
