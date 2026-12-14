CLASS zcl_dyn_json_rows DEFINITION
  PUBLIC
  FINAL
  CREATE PRIVATE.

  PUBLIC SECTION.
*----------------------------------------------------------------------*
* 「行集合」JSON 解析：ZCL_DYN_TABLE_WRITER 的 IV_DATA 从这里进来。
*   合法形态：顶层数组，每个元素一个行对象
*                 [{"MANDT":"001","ID":1,"NAME":"a"},{"ID":2,"NAME":"b"}]
*             或单个行对象
*                 {"ID":1,"NAME":"a"}
*   行对象   ：键 = 字段名（不分大小写，统一转大写），值 = 标量。
*             字符串原样（转义已解码）；数字保留字面量（1.50、1e3、
*             超长整数都不丢精度），类型转换交给目标字段；
*             true -> "X"，false / null -> 空
*   拒绝    ：嵌套对象/数组、同一行重复字段（大小写不同也算）、空键、
*             非对象元素、顶层标量、非法 JSON；旧的 NAME=VALUE; 文本
*             格式直接提示已停用
* 只做语法层，不碰 DDIC：字段是否存在、类型是否匹配由 writer 判断。
* 错误不抛异常，放在 rs_result-error，带 "E: " 前缀
* （ZDYN_MSG 502、510-517，经 ZCL_DYN_MESSAGE）。
*
* 实现用 sXML 读取器的 JSON 模式逐节点读（流式，不受文本长度影响）：
*   [ ... ]            -> array 的 open ... close
*   { ... }            -> object 的 open ... close
*   "键": 值           -> 一个以值类型命名的元素，键在它的 name 属性上：
*                         <str name="键"> 文本 </str>
*                         <num name="键"> 字面量 </num>
*                         <bool name="键"> true|false </bool>
*                         <null name="键"/>   （没有值节点）
* UTF-8 BOM 由读取器自行跳过。
*----------------------------------------------------------------------*
    TYPES: BEGIN OF ty_pair,
             name  TYPE string,
             value TYPE string,
           END OF ty_pair.
    TYPES: tt_pairs TYPE SORTED TABLE OF ty_pair WITH UNIQUE KEY name.
    TYPES: BEGIN OF ty_row,
             pairs TYPE tt_pairs,
           END OF ty_row.
    TYPES: tt_rows TYPE STANDARD TABLE OF ty_row WITH DEFAULT KEY.
    TYPES: BEGIN OF ty_result,
             rows  TYPE tt_rows,
             error TYPE string,
           END OF ty_result.

    CLASS-METHODS parse
      IMPORTING iv_data          TYPE string
      RETURNING VALUE(rs_result) TYPE ty_result.

  PRIVATE SECTION.
    CONSTANTS c_utf8 TYPE abap_encu VALUE 'UTF-8'.

    DATA mo_reader TYPE REF TO if_sxml_reader.
    DATA mt_rows   TYPE tt_rows.
    DATA mr_row    TYPE REF TO ty_row.

    METHODS run
      RETURNING VALUE(rv_error) TYPE string.

    METHODS parse_object
      RETURNING VALUE(rv_error) TYPE string.

    METHODS read_member
      IMPORTING io_open         TYPE REF TO if_sxml_open_element
      RETURNING VALUE(rv_error) TYPE string.

    METHODS member_name
      IMPORTING io_open         TYPE REF TO if_sxml_open_element
      RETURNING VALUE(rv_name)  TYPE string.

    METHODS row_error
      IMPORTING iv_no           TYPE symsgno
                iv_name         TYPE string OPTIONAL
      RETURNING VALUE(rv_error) TYPE string.
ENDCLASS.



CLASS zcl_dyn_json_rows IMPLEMENTATION.


  METHOD parse.
    DATA lv_head TYPE string.
    DATA lv_bom  TYPE string.

* 先看第一个非空白字符：既能把"旧文本格式"和"写坏的 JSON"分开报，
* 也省得对空输入启动读取器
    lv_head = iv_data.
    CONDENSE lv_head.
    IF lv_head IS INITIAL.
      rs_result-error = zcl_dyn_message=>error( iv_no = 502 ).
      RETURN.
    ENDIF.
    lv_bom = cl_abap_conv_in_ce=>uccp( 'FEFF' ).
    IF lv_head+0(1) = lv_bom.
      SHIFT lv_head LEFT.
      CONDENSE lv_head.
    ENDIF.
    DATA lv_first TYPE c LENGTH 1.
    lv_first = lv_head+0(1).
    IF lv_first <> '[' AND lv_first <> '{'.
*     不以对象/数组开头：长得像 JSON 的（字符串、数字）是"顶层标量"，
*     其余一律按已停用的旧文本格式提示
      IF lv_first = '"' OR lv_first CA '-0123456789'.
        rs_result-error = zcl_dyn_message=>error( iv_no = 511 ).
      ELSE.
        rs_result-error = zcl_dyn_message=>error( iv_no = 512 ).
      ENDIF.
      RETURN.
    ENDIF.

    DATA(lo_parser) = NEW zcl_dyn_json_rows( ).
    TRY.
        lo_parser->mo_reader = cl_sxml_string_reader=>create(
                                   cl_abap_conv_codepage=>create_out( codepage = c_utf8 )->convert( iv_data ) ).
        rs_result-error = lo_parser->run( ).
      CATCH cx_root INTO DATA(lx).
        rs_result-error = zcl_dyn_message=>error( iv_no = 510 iv_detail = lx->get_text( ) ).
        RETURN.
    ENDTRY.
    IF rs_result-error IS INITIAL.
      rs_result-rows = lo_parser->mt_rows.
    ENDIF.
  ENDMETHOD.


  METHOD run.
    DATA lo_node TYPE REF TO if_sxml_node.
    DATA lo_open TYPE REF TO if_sxml_open_element.

    TRY.
        " 第一个节点就是顶层的数组或对象（parse 已经按首字符筛过）
        lo_node = mo_reader->read_next_node( ).
        lo_open = CAST if_sxml_open_element( lo_node ).
        IF lo_open->qname-name <> 'array'.
*         单个行对象 = 一行
          APPEND INITIAL LINE TO mt_rows REFERENCE INTO mr_row.
          rv_error = parse_object( ).
          IF rv_error IS INITIAL AND mr_row->pairs IS INITIAL.
            rv_error = row_error( iv_no = 514 ).
          ENDIF.
          mo_reader->read_next_node( ).
          RETURN.
        ENDIF.

        DO.
          lo_node = mo_reader->read_next_node( ).
          CASE lo_node->type.
            WHEN if_sxml_node=>co_nt_element_open.
              lo_open = CAST if_sxml_open_element( lo_node ).
              IF lo_open->qname-name <> 'object'.
                rv_error = zcl_dyn_message=>error( iv_no = 513
                                                   iv_v1 = lines( mt_rows ) + 1
                                                   iv_v2 = lo_open->qname-name ).
                RETURN.
              ENDIF.
              APPEND INITIAL LINE TO mt_rows REFERENCE INTO mr_row.
              rv_error = parse_object( ).
              IF rv_error IS NOT INITIAL.
                RETURN.
              ENDIF.
              IF mr_row->pairs IS INITIAL.
                rv_error = row_error( iv_no = 514 ).
                RETURN.
              ENDIF.
            WHEN if_sxml_node=>co_nt_element_close.
              EXIT.                 " 数组结束
            WHEN OTHERS.
              rv_error = zcl_dyn_message=>error( iv_no = 513
                                                 iv_v1 = lines( mt_rows ) + 1
                                                 iv_v2 = 'scalar' ).
              RETURN.
          ENDCASE.
        ENDDO.

*       顶层值之后只能是结束标记；后面还有内容时读取器抛解析异常
        mo_reader->read_next_node( ).

      CATCH cx_root INTO DATA(lx).
        rv_error = zcl_dyn_message=>error( iv_no = 510 iv_detail = lx->get_text( ) ).
    ENDTRY.
  ENDMETHOD.


  METHOD parse_object.
    DATA lo_node TYPE REF TO if_sxml_node.

    DO.
      lo_node = mo_reader->read_next_node( ).
      CASE lo_node->type.
        WHEN if_sxml_node=>co_nt_element_open.
          rv_error = read_member( CAST if_sxml_open_element( lo_node ) ).
          IF rv_error IS NOT INITIAL.
            RETURN.
          ENDIF.
        WHEN if_sxml_node=>co_nt_element_close.
          RETURN.                 " 行对象结束
        WHEN OTHERS.
          " 合法 JSON 到不了这里；到了就是状态错位，按解析失败处理
          rv_error = zcl_dyn_message=>error( iv_no = 510 iv_detail = 'unexpected token in row object' ).
          RETURN.
      ENDCASE.
    ENDDO.
  ENDMETHOD.


  METHOD read_member.
    DATA lv_kind TYPE string.
    DATA lv_name TYPE string.
    DATA lv_val  TYPE string.

    lv_kind = io_open->qname-name.
    lv_name = to_upper( member_name( io_open ) ).
    IF lv_kind = 'object' OR lv_kind = 'array'.
      rv_error = row_error( iv_no = 515 iv_name = lv_name ).
      RETURN.
    ENDIF.
    IF lv_name IS INITIAL.
      rv_error = row_error( iv_no = 517 ).
      RETURN.
    ENDIF.

    CASE lv_kind.
      WHEN 'null'.
        CLEAR lv_val.             " null 没有值节点
      WHEN OTHERS.
        lv_val = CAST if_sxml_value_node( mo_reader->read_next_node( ) )->if_sxml_value~get_value( ).
        IF lv_kind = 'bool'.
          lv_val = COND string( WHEN lv_val = 'true' THEN 'X' ELSE space ).
        ENDIF.
    ENDCASE.
*   成员元素自己的结束标签
    mo_reader->read_next_node( ).

    INSERT VALUE ty_pair( name = lv_name value = lv_val ) INTO TABLE mr_row->pairs.
    IF sy-subrc <> 0.
      rv_error = row_error( iv_no = 516 iv_name = lv_name ).
    ENDIF.
  ENDMETHOD.


  METHOD member_name.
    LOOP AT io_open->get_attributes( ) INTO DATA(lo_attr).
      IF lo_attr->qname-name = 'name'.
        rv_name = lo_attr->if_sxml_value~get_value( ).
        RETURN.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD row_error.
    " 行号 = 已经开始的行数（当前行在建表时就计入）
    rv_error = zcl_dyn_message=>error( iv_no = iv_no
                                       iv_v1 = lines( mt_rows )
                                       iv_v2 = iv_name ).
  ENDMETHOD.
ENDCLASS.
