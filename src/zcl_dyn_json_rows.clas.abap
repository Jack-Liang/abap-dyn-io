CLASS zcl_dyn_json_rows DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
*----------------------------------------------------------------------*
* 「行集合」JSON 解析（v2）：实现 ZIF_DYN_ROW_SOURCE，解析逻辑与 v1
* 一致，类型权威定义在接口上（类内用 zif_dyn_row_source=> 全名引用，
* 不用 ALIASES——abaplint 对 ALIASES 报 parser_error，DEV_ENV §8）。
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
* 只做语法层，不碰 DDIC：字段是否存在、类型是否匹配由写编排器判断。
* 错误不抛异常，放在 rs_result-error（文本经 ZCL_DYN_MESSAGE，号经
* zif_dyn_msg_no；v2 无前缀协议）。
* CREATE PUBLIC：编排器经依赖注入持有本类（ZIF_DYN_ROW_SOURCE）。
*
* parse 可重入（评审 2026-12-15）：解析状态（读取器/行集合/当前行）
* 全部是局部变量沿 parse -> run -> parse_object -> read_member 参数
* 下传，不落实例属性——同实例连续 parse 互不污染，重入性由构造保证，
* 不靠调用纪律。回归测试：reentrant_parse_clean。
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
    INTERFACES zif_dyn_row_source.

  PRIVATE SECTION.
    " 注意：ABAP_ENCU 数据元素在本 816 系统不存在（abaplint 查得到、
    " 真编译查不到），码页字面量直接内联 'UTF-8'

    METHODS run
      IMPORTING io_reader       TYPE REF TO if_sxml_reader
      CHANGING  ct_rows         TYPE zif_dyn_row_source=>tt_rows
      RETURNING VALUE(rv_error) TYPE string.

    METHODS parse_object
      IMPORTING io_reader       TYPE REF TO if_sxml_reader
                it_rows         TYPE zif_dyn_row_source=>tt_rows
      CHANGING  cr_row          TYPE REF TO zif_dyn_row_source=>ty_row
      RETURNING VALUE(rv_error) TYPE string.

    METHODS read_member
      IMPORTING io_open         TYPE REF TO if_sxml_open_element
                io_reader       TYPE REF TO if_sxml_reader
                it_rows         TYPE zif_dyn_row_source=>tt_rows
      CHANGING  cr_row          TYPE REF TO zif_dyn_row_source=>ty_row
      RETURNING VALUE(rv_error) TYPE string.

    METHODS member_name
      IMPORTING io_open         TYPE REF TO if_sxml_open_element
      RETURNING VALUE(rv_name)  TYPE string.

    METHODS row_error
      IMPORTING it_rows         TYPE zif_dyn_row_source=>tt_rows
                iv_no           TYPE symsgno
                iv_name         TYPE string OPTIONAL
      RETURNING VALUE(rv_error) TYPE string.
ENDCLASS.



CLASS zcl_dyn_json_rows IMPLEMENTATION.


  METHOD zif_dyn_row_source~parse.
    DATA lv_head TYPE string.
    DATA lv_char TYPE c LENGTH 1.
    DATA lv_nl   TYPE c LENGTH 1.
    DATA lv_tab  TYPE c LENGTH 1.
    DATA lv_cr   TYPE c LENGTH 1.
    DATA lv_off  TYPE i.
    DATA lv_len  TYPE i.

* 先看第一个非空白字符：既能把"旧文本格式"和"写坏的 JSON"分开报，
* 也省得对空输入启动读取器。
* 816 实测：CONDENSE 只认空格，\n / \t 开头的合法 JSON 会被误判成
* 旧文本格式（512）——显式剥 BOM + 跳过全部前导空白（RFC 8259 WS）
    lv_nl  = cl_abap_char_utilities=>newline.
    lv_tab = cl_abap_char_utilities=>horizontal_tab.
    lv_cr  = cl_abap_char_utilities=>cr_lf.        " c2 -> c1 取首字符 \r
    lv_head = iv_data.
    IF lv_head IS NOT INITIAL.
      lv_char = lv_head+0(1).
      IF lv_char = cl_abap_conv_in_ce=>uccp( 'FEFF' ).
        lv_head = lv_head+1.
      ENDIF.
    ENDIF.
    lv_len = strlen( lv_head ).
    lv_off = 0.
    WHILE lv_off < lv_len.
      lv_char = lv_head+lv_off(1).
      IF lv_char <> space AND lv_char <> lv_nl
         AND lv_char <> lv_tab AND lv_char <> lv_cr.
        EXIT.
      ENDIF.
      lv_off = lv_off + 1.
    ENDWHILE.
    lv_head = lv_head+lv_off.
    IF lv_head IS INITIAL.
      rs_result-error = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_data_empty ).
      RETURN.
    ENDIF.
    DATA lv_first TYPE c LENGTH 1.
    lv_first = lv_head+0(1).
    IF lv_first <> '[' AND lv_first <> '{'.
*     不以对象/数组开头：长得像 JSON 的（字符串、数字）是"顶层标量"，
*     其余一律按已停用的旧文本格式提示
      IF lv_first = '"' OR lv_first CA '-0123456789'.
        rs_result-error = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_json_top_scalar ).
      ELSE.
        rs_result-error = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_json_legacy_fmt ).
      ENDIF.
      RETURN.
    ENDIF.

    TRY.
        DATA(lo_reader) = cl_sxml_string_reader=>create(
                            cl_abap_conv_codepage=>create_out( codepage = 'UTF-8' )->convert( iv_data ) ).
        DATA lt_rows TYPE zif_dyn_row_source=>tt_rows.
        rs_result-error = run( EXPORTING io_reader = lo_reader CHANGING ct_rows = lt_rows ).
      CATCH cx_root INTO DATA(lx).
        rs_result-error = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_json_syntax
                                                  iv_detail = lx->get_text( ) ).
        RETURN.
    ENDTRY.
    IF rs_result-error IS INITIAL.
      rs_result-rows = lt_rows.
    ENDIF.
  ENDMETHOD.


  METHOD run.
    TRY.
        " 第一个节点就是顶层的数组或对象（parse 已经按首字符筛过）
        DATA(lo_node) = io_reader->read_next_node( ).
        DATA(lo_open) = CAST if_sxml_open_element( lo_node ).
        IF lo_open->qname-name <> 'array'.
*         单个行对象 = 一行
          APPEND INITIAL LINE TO ct_rows REFERENCE INTO DATA(lr_row).
          rv_error = parse_object( EXPORTING io_reader = io_reader
                                             it_rows   = ct_rows
                                   CHANGING  cr_row    = lr_row ).
          IF rv_error IS INITIAL AND lr_row->pairs IS INITIAL.
            rv_error = row_error( it_rows = ct_rows iv_no = zif_dyn_msg_no=>c_no_json_row_empty ).
          ENDIF.
          io_reader->read_next_node( ).
          RETURN.
        ENDIF.

        DO.
          lo_node = io_reader->read_next_node( ).
          CASE lo_node->type.
            WHEN if_sxml_node=>co_nt_element_open.
              lo_open = CAST if_sxml_open_element( lo_node ).
              IF lo_open->qname-name <> 'object'.
                rv_error = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_json_row_not_object
                                                   iv_v1 = lines( ct_rows ) + 1
                                                   iv_v2 = lo_open->qname-name ).
                RETURN.
              ENDIF.
              APPEND INITIAL LINE TO ct_rows REFERENCE INTO lr_row.
              rv_error = parse_object( EXPORTING io_reader = io_reader
                                                 it_rows   = ct_rows
                                       CHANGING  cr_row    = lr_row ).
              IF rv_error IS NOT INITIAL.
                RETURN.
              ENDIF.
              IF lr_row->pairs IS INITIAL.
                rv_error = row_error( it_rows = ct_rows iv_no = zif_dyn_msg_no=>c_no_json_row_empty ).
                RETURN.
              ENDIF.
            WHEN if_sxml_node=>co_nt_element_close.
              EXIT.                 " 数组结束
            WHEN OTHERS.
              rv_error = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_json_row_not_object
                                                 iv_v1 = lines( ct_rows ) + 1
                                                 iv_v2 = 'scalar' ).
              RETURN.
          ENDCASE.
        ENDDO.

*       顶层值之后只能是结束标记；后面还有内容时读取器抛解析异常
        io_reader->read_next_node( ).

      CATCH cx_root INTO DATA(lx).
        rv_error = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_json_syntax
                                           iv_detail = lx->get_text( ) ).
    ENDTRY.
  ENDMETHOD.


  METHOD parse_object.
    DO.
      DATA(lo_node) = io_reader->read_next_node( ).
      CASE lo_node->type.
        WHEN if_sxml_node=>co_nt_element_open.
          rv_error = read_member( EXPORTING io_open   = CAST if_sxml_open_element( lo_node )
                                            io_reader = io_reader
                                            it_rows   = it_rows
                                  CHANGING  cr_row    = cr_row ).
          IF rv_error IS NOT INITIAL.
            RETURN.
          ENDIF.
        WHEN if_sxml_node=>co_nt_element_close.
          RETURN.                 " 行对象结束
        WHEN OTHERS.
          " 合法 JSON 到不了这里；到了就是状态错位，按解析失败处理
          rv_error = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_json_syntax
                                             iv_detail = 'unexpected token in row object' ).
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
      rv_error = row_error( it_rows = it_rows iv_no = zif_dyn_msg_no=>c_no_json_nested iv_name = lv_name ).
      RETURN.
    ENDIF.
    IF lv_name IS INITIAL.
      rv_error = row_error( it_rows = it_rows iv_no = zif_dyn_msg_no=>c_no_json_name_empty ).
      RETURN.
    ENDIF.

    CASE lv_kind.
      WHEN 'null'.
        CLEAR lv_val.             " null 没有值节点
      WHEN OTHERS.
        lv_val = CAST if_sxml_value_node( io_reader->read_next_node( ) )->if_sxml_value~get_value( ).
        IF lv_kind = 'bool'.
          lv_val = COND string( WHEN lv_val = 'true' THEN 'X' ELSE space ).
        ENDIF.
    ENDCASE.
*   成员元素自己的结束标签
    io_reader->read_next_node( ).

    INSERT VALUE zif_dyn_row_source=>ty_pair( name = lv_name value = lv_val ) INTO TABLE cr_row->pairs.
    IF sy-subrc <> 0.
      rv_error = row_error( it_rows = it_rows iv_no = zif_dyn_msg_no=>c_no_json_dup_field iv_name = lv_name ).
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
                                       iv_v1 = lines( it_rows )
                                       iv_v2 = iv_name ).
  ENDMETHOD.
ENDCLASS.
