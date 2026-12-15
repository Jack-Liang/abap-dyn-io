INTERFACE zif_dyn_authority
  PUBLIC.

*----------------------------------------------------------------------*
* 授权检查的抽象（AUTHORITY-CHECK 的可替身出口）。
* 实现类 ZCL_DYN_AUTH_SAP（阶段 3）：
*   check_tabu_write = S_TABU_DIS ACTVT 02 + DICBERCLS
*   check_tabu_read  = S_TABU_DIS ACTVT 03 + DICBERCLS
*   check_s_develop  = S_DEVELOP（OBJNAME 固定 ZAI_DYN）
* 只回答"有没有权限"；失败时的消息号由编排器按上下文给
* （写 508 / 查 609 / runner 701），本接口不做文本。
*----------------------------------------------------------------------*
  METHODS check_tabu_write
    IMPORTING iv_authgrp   TYPE dd02l-authclass
    RETURNING VALUE(rv_ok) TYPE abap_bool.

  METHODS check_tabu_read
    IMPORTING iv_authgrp   TYPE dd02l-authclass
    RETURNING VALUE(rv_ok) TYPE abap_bool.

  METHODS check_s_develop
    RETURNING VALUE(rv_ok) TYPE abap_bool.

ENDINTERFACE.
