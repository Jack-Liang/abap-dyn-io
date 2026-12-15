INTERFACE zif_dyn_row_source
  PUBLIC.

*----------------------------------------------------------------------*
* 「行集合」解析的抽象：IV_DATA(JSON) -> 行集合。
* 行集合类型在这里是权威定义，实现类（ZCL_DYN_JSON_ROWS，阶段 3 实现
* 本接口）与消费方（写编排器 / 写策略）一律引用 zif_dyn_row_source=>ty_*。
*   行集合 = 行对象数组或单个行对象；行对象 = 字段名/值对：
*   名字统一大写、值是标量字符串（true -> X，false/null -> 空，
*   数字保留字面量）。只做语法层，不碰 DDIC。
* 错误不抛异常，放 rs_result-error（消息号经 zif_dyn_msg_no）。
*----------------------------------------------------------------------*
  TYPES: BEGIN OF ty_pair,
           name  TYPE string,
           value TYPE string,
         END OF ty_pair.
  TYPES tt_pairs TYPE SORTED TABLE OF ty_pair WITH UNIQUE KEY name.
  TYPES: BEGIN OF ty_row,
           pairs TYPE tt_pairs,
         END OF ty_row.
  TYPES tt_rows TYPE STANDARD TABLE OF ty_row WITH DEFAULT KEY.
  TYPES: BEGIN OF ty_result,
           rows  TYPE tt_rows,
           error TYPE string,
         END OF ty_result.

  METHODS parse
    IMPORTING iv_data          TYPE string
    RETURNING VALUE(rs_result) TYPE ty_result.

ENDINTERFACE.
