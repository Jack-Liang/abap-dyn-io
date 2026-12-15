CLASS zcl_dyn_message DEFINITION
  PUBLIC
  FINAL
  CREATE PRIVATE.

  PUBLIC SECTION.
*----------------------------------------------------------------------*
* 消息类 ZDYN_MSG 的统一出口（v2）。对外文本一律从 T100 取，代码里
* 不再手拼英文句子；这里负责：
*   1) 把 MESSAGE ... INTO 的结果包成字符串
*   2) iv_detail 原样接在文本后面（": " 分隔）。MESSAGE 的 & 占位符
*      每个实参只保留前 50 个字符，数据库异常这类需要完整回显的
*      长文本走 iv_detail，不要塞进占位符。
* v2 无前缀协议（D3）：成败由 ZDYN_S_RESULT-SUCCESS / MSG_NO 表达，
* 不在文本里编码 —— error( ) / success( ) 仅保留语义入口，渲染相同。
* 占位符依次取 iv_v1..iv_v4；实参先按内部格式转成文本（整数不带千分
* 位，日期是 YYYYMMDD），避免运行时按登录语言重排（a4h/816 实测
* INT4 1000 → "1.000"）。
* 消息号常量一律引用 zif_dyn_msg_no=>c_*，不写裸数字。
* 消息号在 T100 里不存在时 MESSAGE 不报错，文本会退化成
* "TYPE:ID:NUMBER 参数" 的形态；本地测试类把 T100 里的每个消息号都
* 取一遍来兜底。
*----------------------------------------------------------------------*
    CLASS-METHODS error
      IMPORTING iv_no          TYPE symsgno
                iv_v1          TYPE any OPTIONAL
                iv_v2          TYPE any OPTIONAL
                iv_v3          TYPE any OPTIONAL
                iv_v4          TYPE any OPTIONAL
                iv_detail      TYPE clike OPTIONAL
      RETURNING VALUE(rv_text) TYPE string.

    CLASS-METHODS success
      IMPORTING iv_no          TYPE symsgno
                iv_v1          TYPE any OPTIONAL
                iv_v2          TYPE any OPTIONAL
                iv_v3          TYPE any OPTIONAL
                iv_v4          TYPE any OPTIONAL
                iv_detail      TYPE clike OPTIONAL
      RETURNING VALUE(rv_text) TYPE string.

*   信封失败侧统一出口（评审 2026-12-15 P3：三个编排器的 fail/fail_text
*   收敛到此处，ZDYN_S_RESULT 失败形态只有这一处定义）：
*   fill_error = 渲染 T100 并填信封（success=空 + msg_no + message）；
*   fill_text  = 文本型错误（msg_no='000'，解析器原话等无号文本）
    CLASS-METHODS fill_error
      IMPORTING iv_no          TYPE symsgno
                iv_v1          TYPE any OPTIONAL
                iv_v2          TYPE any OPTIONAL
                iv_v3          TYPE any OPTIONAL
                iv_v4          TYPE any OPTIONAL
                iv_detail      TYPE clike OPTIONAL
      CHANGING  cs_result      TYPE zdyn_s_result.

    CLASS-METHODS fill_text
      IMPORTING iv_message     TYPE string
      CHANGING  cs_result      TYPE zdyn_s_result.

  PRIVATE SECTION.
    CONSTANTS c_msgid TYPE symsgid VALUE 'ZDYN_MSG'.

    CLASS-METHODS render
      IMPORTING iv_type        TYPE symsgty
                iv_no          TYPE symsgno
                iv_v1          TYPE any OPTIONAL
                iv_v2          TYPE any OPTIONAL
                iv_v3          TYPE any OPTIONAL
                iv_v4          TYPE any OPTIONAL
                iv_detail      TYPE clike OPTIONAL
      RETURNING VALUE(rv_text) TYPE string.
ENDCLASS.



CLASS zcl_dyn_message IMPLEMENTATION.


  METHOD render.
    DATA lv_msg TYPE string.
    " 占位符实参先按内部格式转文本：直接赋值 string 取整数（无千分位）、
    " 日期（YYYYMMDD）内部格式。若把 TYPE any 原值直接交给 MESSAGE，
    " 运行时会按登录语言的数字格式重排（a4h/816 实测 INT4 1000 → "1.000"）
    DATA: lv_v1 TYPE string,
          lv_v2 TYPE string,
          lv_v3 TYPE string,
          lv_v4 TYPE string.
    IF iv_v1 IS SUPPLIED. lv_v1 = iv_v1. ENDIF.
    IF iv_v2 IS SUPPLIED. lv_v2 = iv_v2. ENDIF.
    IF iv_v3 IS SUPPLIED. lv_v3 = iv_v3. ENDIF.
    IF iv_v4 IS SUPPLIED. lv_v4 = iv_v4. ENDIF.

    MESSAGE ID c_msgid TYPE iv_type NUMBER iv_no
            WITH lv_v1 lv_v2 lv_v3 lv_v4 INTO lv_msg.
    rv_text = lv_msg.
    IF iv_detail IS NOT INITIAL.
      rv_text = |{ rv_text }: { iv_detail }|.
    ENDIF.
  ENDMETHOD.


  METHOD error.
    rv_text = render( iv_type = 'E' iv_no = iv_no
                      iv_v1 = iv_v1 iv_v2 = iv_v2 iv_v3 = iv_v3 iv_v4 = iv_v4
                      iv_detail = iv_detail ).
  ENDMETHOD.


  METHOD success.
    rv_text = render( iv_type = 'S' iv_no = iv_no
                      iv_v1 = iv_v1 iv_v2 = iv_v2 iv_v3 = iv_v3 iv_v4 = iv_v4
                      iv_detail = iv_detail ).
  ENDMETHOD.


  METHOD fill_error.
    cs_result-success = abap_false.
    cs_result-msg_no  = iv_no.
    cs_result-message = error( iv_no = iv_no
                               iv_v1 = iv_v1 iv_v2 = iv_v2 iv_v3 = iv_v3 iv_v4 = iv_v4
                               iv_detail = iv_detail ).
  ENDMETHOD.


  METHOD fill_text.
    cs_result-success = abap_false.
    cs_result-msg_no  = '000'.
    cs_result-message = iv_message.
  ENDMETHOD.
ENDCLASS.
