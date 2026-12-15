INTERFACE zif_dyn_audit
  PUBLIC.

*----------------------------------------------------------------------*
* 审计留痕的抽象。实现类 ZCL_DYN_AUDIT_BAL（阶段 3，BAL_LOG_CREATE /
* MSG_ADD / DB_SAVE，SLG1 可查）。
* 职责边界：BAL 元数据通道走本接口（常开）；ACID 检查点组
* ZDYN_CONTROL 的 LOG-POINT 完整载荷在编排器入口另行直发，不经本接口
* （SAAB 变式按需开）。
* rv_log_id 为 BAL 日志号（BALOGNR，与 ZDYN_S_RESULT-LOG_ID 同型），
* 由编排器放进信封回传调用方；取不到时为空。
*----------------------------------------------------------------------*
  METHODS log_call
    IMPORTING iv_tool          TYPE string
              iv_params_summary TYPE string
    RETURNING VALUE(rv_log_id) TYPE string.

ENDINTERFACE.
