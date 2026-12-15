INTERFACE zif_dyn_table_meta
  PUBLIC.

*----------------------------------------------------------------------*
* 目标表元数据与动态 SQL 构件的抽象（DD02L / DD03L / RTTI 的封装口）。
* 实现类 ZCL_DYN_META_DDIC（阶段 3）；测试替身按本接口伪造。
* 转义红线：build_key_where / build_literal 是动态 WHERE / SET 值进
* 动态语句的唯一通道，调用方禁止绕过直拼字符串。
* 错误不抛异常，放 ev_error（文本走 ZDYN_MSG，号经 zif_dyn_msg_no）。
*----------------------------------------------------------------------*
  TYPES: BEGIN OF ty_table_meta,
           exists   TYPE abap_bool,
           tabclass TYPE dd02l-tabclass,
           authgrp  TYPE dd02l-authclass,
           clidep   TYPE dd02l-clidep,
           msg      TYPE string,
         END OF ty_table_meta.
  TYPES: BEGIN OF ty_key_field,
           fieldname TYPE fieldname,
           datatype  TYPE dd03l-datatype,
         END OF ty_key_field.
  TYPES tt_key_fields TYPE STANDARD TABLE OF ty_key_field WITH DEFAULT KEY.

*   表存在性 + tabclass / 权限组 / CLIDEP（错误文本在 rs_meta-msg）
  METHODS get_table_meta
    IMPORTING iv_table       TYPE tabname
    RETURNING VALUE(rs_meta) TYPE ty_table_meta.

*   主键字段清单（含类型；类型决定 WHERE/SET 字面量的构造分支）
  METHODS get_key_fields
    IMPORTING iv_table       TYPE tabname
    RETURNING VALUE(rt_keys) TYPE tt_key_fields.

*   运行期结构描述符（RTTI describe_by_name 的封装；失败给 ev_error，
*   消息 529）
  METHODS get_struct_descr
    IMPORTING iv_table         TYPE tabname
    EXPORTING ev_error         TYPE string
    RETURNING VALUE(ro_struct) TYPE REF TO cl_abap_structdescr.

*   主键 WHERE 片段：按 it_key 逐字段从 ir_row 取值构造，字符类加引号
*   并转义单引号；数值类只允许白名单类型裸写，RAW 等直接 ev_error。
*   ir_row 指向与目标表行结构同形的工作区。
  METHODS build_key_where
    IMPORTING it_key          TYPE tt_key_fields
              ir_row          TYPE REF TO data
    EXPORTING ev_error        TYPE string
    RETURNING VALUE(rv_where) TYPE string.

*   SET 值字面量：按目标字段类型把字符串值构造成可入动态语句的字面量
*   （字符类加引号转义；数值类白名单内裸写）。PATCH 的 SET 子句专用。
  METHODS build_literal
    IMPORTING iv_value          TYPE string
              iv_datatype       TYPE dd03l-datatype
    EXPORTING ev_error          TYPE string
    RETURNING VALUE(rv_literal) TYPE string.

ENDINTERFACE.
