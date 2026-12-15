CLASS zcl_dyn_audit_bal DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
*----------------------------------------------------------------------*
* ZIF_DYN_AUDIT 的 SAP 实现：BAL 元数据通道（常开，D6）。
*   BAL_LOG_CREATE（对象 ZDYN / 子对象 TOOL / extnumber = 调用摘要）
*   -> BAL_LOG_MSG_ADD（ZDYN_MSG 538，v1 = 摘要前 50 字符）
*   -> BAL_DB_SAVE（E_NEW_LOGNUMBERS 取回日志号）
*   -> rv_log_id = BALOGNR（与 ZDYN_S_RESULT-LOG_ID 同型，回传关联）
*   ACID 检查点组 ZDYN_CONTROL 的 LOG-POINT 完整载荷在编排器入口另行
*   直发（SAAB 变式按需开），不经本类。
* 部署前提：SLG0 建 ZDYN/TOOL（手工步骤，abapGit 不可传输，阶段 6 部署
* 清单）——对象未建时 BAL_LOG_CREATE 失败，本类返回空 log_id 不抛异常
* （审计失败不阻断业务调用）。
* 测试矩阵：AUDIT_BAL 的参数断言在编排器测试里以接口替身完成；本类
* 测试只做冒烟（SLG0 未建环境返回空）。
*----------------------------------------------------------------------*
    INTERFACES zif_dyn_audit.

  PRIVATE SECTION.
    CONSTANTS: c_object    TYPE balobj_d    VALUE 'ZDYN',
               c_subobject TYPE balsubobj   VALUE 'TOOL',
               c_msgid     TYPE symsgid    VALUE 'ZDYN_MSG'.
ENDCLASS.



CLASS zcl_dyn_audit_bal IMPLEMENTATION.


  METHOD zif_dyn_audit~log_call.
    DATA: ls_log     TYPE bal_s_log,
          lv_handle  TYPE balloghndl,
          ls_msg     TYPE bal_s_msg,
          lt_handles TYPE bal_t_logh,
          lt_new     TYPE bal_t_lgnm.
    TRY.
        ls_log-object    = c_object.
        ls_log-subobject = c_subobject.
        " extnumber：SLG1 里按调用摘要检索的入口（截断到字段长度）
        ls_log-extnumber = iv_params_summary.
        CALL FUNCTION 'BAL_LOG_CREATE'
          EXPORTING
            i_s_log                 = ls_log
          IMPORTING
            e_log_handle            = lv_handle
          EXCEPTIONS
            log_header_inconsistent = 1
            OTHERS                  = 2.
        IF sy-subrc <> 0.
          RETURN.
        ENDIF.

        ls_msg-msgty = 'I'.
        ls_msg-msgid = c_msgid.
        ls_msg-msgno = zif_dyn_msg_no=>c_no_tool_call_logged.
        ls_msg-msgv1 = iv_params_summary.
        CALL FUNCTION 'BAL_LOG_MSG_ADD'
          EXPORTING
            i_log_handle = lv_handle
            i_s_msg      = ls_msg
          EXCEPTIONS
            log_not_found = 1
            msg_inconsistent = 2
            OTHERS           = 3.
        IF sy-subrc <> 0.
          RETURN.
        ENDIF.

        APPEND lv_handle TO lt_handles.
        CALL FUNCTION 'BAL_DB_SAVE'
          EXPORTING
            i_save_all       = abap_false
            i_t_log_handle   = lt_handles
          IMPORTING
            e_new_lognumbers = lt_new
          EXCEPTIONS
            log_not_found    = 1
            save_not_allowed = 2
            OTHERS           = 3.
        IF sy-subrc <> 0.
          RETURN.
        ENDIF.

        " i_save_all=false + 单句柄 -> 返回表恰有一行（其排序键非 log_handle，
        " 按 handle 条件读会退化成顺序读，ATC P2）
        READ TABLE lt_new INTO DATA(ls_new) INDEX 1.
        IF sy-subrc = 0.
          rv_log_id = ls_new-lognumber.
        ENDIF.
      CATCH cx_root.
        CLEAR rv_log_id.
    ENDTRY.
  ENDMETHOD.
ENDCLASS.
