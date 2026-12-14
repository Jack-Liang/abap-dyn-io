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
    CONSTANTS: c_prefix_error TYPE string VALUE 'E: ',
               c_prefix_ok    TYPE string VALUE 'OK: '.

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

    MESSAGE ID c_msgid TYPE iv_type NUMBER iv_no
            WITH iv_v1 iv_v2 iv_v3 iv_v4 INTO lv_msg.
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
