CLASS zcl_dyn_auth_sap DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
*----------------------------------------------------------------------*
* ZIF_DYN_AUTHORITY 的 SAP 实现：三个 AUTHORITY-CHECK。
*   check_tabu_write : S_TABU_DIS ACTVT 02 + DICBERCLS（写编排器用）
*   check_tabu_read  : S_TABU_DIS ACTVT 03 + DICBERCLS（query 新增，D7）
*   check_s_develop  : S_DEVELOP（runner 用）—— OBJNAME 固定 ZAI_DYN：
*     不要改这个值！OBJNAME 是授权对象里已授出的字段值，改了等于把
*     所有按旧值授出的 S_DEVELOP 一次性作废（D2 / 开发约定）。
* 只回答"有没有权限"（布尔）；失败时的消息号由编排器按上下文给
* （写 508 / 查 609 / runner 701），本类不做文本。
* AUTHORITY-CHECK 无法替身注入，本类不做单测断言授权结果；测试类只做
* 冒烟（三方法可调用、返回布尔），授权正确性靠 STAUTHTRACE 实测
* （DEV_ENVIRONMENT §5，阶段 8）。
*----------------------------------------------------------------------*
    INTERFACES zif_dyn_authority.

    ALIASES: check_tabu_write FOR zif_dyn_authority~check_tabu_write,
             check_tabu_read  FOR zif_dyn_authority~check_tabu_read,
             check_s_develop  FOR zif_dyn_authority~check_s_develop.

  PRIVATE SECTION.
    " runner 的 S_DEVELOP OBJNAME：v2 家族名（D2），硬编码勿改
    CONSTANTS c_s_develop_objname TYPE c LENGTH 30 VALUE 'ZAI_DYN'.
ENDCLASS.



CLASS zcl_dyn_auth_sap IMPLEMENTATION.


  METHOD zif_dyn_authority~check_tabu_write.
    AUTHORITY-CHECK OBJECT 'S_TABU_DIS'
      ID 'ACTVT'     FIELD '02'
      ID 'DICBERCLS' FIELD iv_authgrp.
    rv_ok = xsdbool( sy-subrc = 0 ).
  ENDMETHOD.


  METHOD zif_dyn_authority~check_tabu_read.
    AUTHORITY-CHECK OBJECT 'S_TABU_DIS'
      ID 'ACTVT'     FIELD '03'
      ID 'DICBERCLS' FIELD iv_authgrp.
    rv_ok = xsdbool( sy-subrc = 0 ).
  ENDMETHOD.


  METHOD zif_dyn_authority~check_s_develop.
    AUTHORITY-CHECK OBJECT 'S_DEVELOP'
      ID 'DEVCLASS' FIELD '$TMP'
      ID 'OBJTYPE'  FIELD 'PROG'
      ID 'OBJNAME'  FIELD c_s_develop_objname
      ID 'P_GROUP'  FIELD ' '
      ID 'ACTVT'    FIELD '01'.
    rv_ok = xsdbool( sy-subrc = 0 ).
  ENDMETHOD.
ENDCLASS.
