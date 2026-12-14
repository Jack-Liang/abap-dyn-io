CLASS zcl_dyn_message DEFINITION
  PUBLIC
  FINAL
  CREATE PRIVATE.

  PUBLIC SECTION.
*----------------------------------------------------------------------*
* 消息类 ZDYN_MSG 的统一出口。工具集里所有对外文本都从 T100 取，代码里
* 不再手拼英文句子；这里负责：
*   1) 把 MESSAGE ... INTO 的结果包成字符串
*   2) 按返回协议加前缀：error( )   -> "E: "
*                        success( ) -> "OK: "
*   3) iv_detail 原样接在文本后面（": " 分隔）。MESSAGE 的 & 占位符
*      每个实参只保留前 50 个字符，数据库异常这类需要完整回显的
*      长文本走 iv_detail，不要塞进占位符。
* 占位符依次取 iv_v1..iv_v4；实参不限类型，按内部格式转成文本
* （整数不带千分位，日期是 YYYYMMDD）。
* 消息号在 T100 里不存在时 MESSAGE 不报错，文本会变成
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

  PRIVATE SECTION.
    CONSTANTS c_msgid TYPE symsgid VALUE 'ZDYN_MSG'.
    " 反引号字面量：a4h/816 实测单引号字符字面量 'E: ' 在 VALUE/&& 上下文
    " 会丢失尾随空格（反引号与字符串模板保留），这里必须用反引号保证前缀
    " 格式 "E: "/"OK: " 稳定（见 DEVELOPMENT_PLAN 阶段 7 前缀协议废弃前的过渡）
    CONSTANTS: c_prefix_error TYPE string VALUE `E: `,
               c_prefix_ok    TYPE string VALUE `OK: `.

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

    CASE iv_type.
      WHEN 'E' OR 'A' OR 'X'.
        rv_text = c_prefix_error && rv_text.
      WHEN 'S' OR 'I'.
        rv_text = c_prefix_ok && rv_text.
    ENDCASE.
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
ENDCLASS.
