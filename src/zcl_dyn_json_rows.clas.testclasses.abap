CLASS ltcl_dyn_json_rows DEFINITION FINAL
  FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.
  PRIVATE SECTION.
    " JSON 字面量一律用反引号：|...| 模板会把 {} 当表达式分隔符，
    " 反引号里 \n 等才是 JSON 要的两个字符
    METHODS array_of_rows FOR TESTING.
    METHODS single_object FOR TESTING.
    METHODS keys_are_uppercased FOR TESTING.
    METHODS strings_decoded FOR TESTING.
    METHODS numbers_kept_verbatim FOR TESTING.
    METHODS bool_and_null FOR TESTING.
    METHODS whitespace_and_bom FOR TESTING.
    METHODS empty_input FOR TESTING.
    METHODS legacy_format FOR TESTING.
    METHODS top_level_scalar FOR TESTING.
    METHODS invalid_json FOR TESTING.
    METHODS element_not_object FOR TESTING.
    METHODS empty_row FOR TESTING.
    METHODS nested_value FOR TESTING.
    METHODS duplicate_field FOR TESTING.
    METHODS empty_key FOR TESTING.
    METHODS no_rows FOR TESTING.
    METHODS reentrant_parse_clean FOR TESTING.
ENDCLASS.

CLASS ltcl_dyn_json_rows IMPLEMENTATION.
  METHOD array_of_rows.
    DATA(rs) = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `[{"id":1,"name":"a"},{"id":2,"name":"b"}]` ).
    cl_abap_unit_assert=>assert_initial( rs-error ).
    cl_abap_unit_assert=>assert_equals( exp = 2 act = lines( rs-rows ) ).
    cl_abap_unit_assert=>assert_equals( exp = '1' act = rs-rows[ 1 ]-pairs[ name = 'ID' ]-value ).
    cl_abap_unit_assert=>assert_equals( exp = 'b' act = rs-rows[ 2 ]-pairs[ name = 'NAME' ]-value ).
  ENDMETHOD.

  METHOD single_object.
    DATA(rs) = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `{"ID":1,"NAME":"a"}` ).
    cl_abap_unit_assert=>assert_initial( rs-error ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = lines( rs-rows ) ).
    cl_abap_unit_assert=>assert_equals( exp = 2 act = lines( rs-rows[ 1 ]-pairs ) ).
  ENDMETHOD.

  METHOD keys_are_uppercased.
    DATA(rs) = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `[{"Mandt":"001","char20":"K"}]` ).
    cl_abap_unit_assert=>assert_initial( rs-error ).
    cl_abap_unit_assert=>assert_equals( exp = '001' act = rs-rows[ 1 ]-pairs[ name = 'MANDT' ]-value ).
    cl_abap_unit_assert=>assert_equals( exp = 'K' act = rs-rows[ 1 ]-pairs[ name = 'CHAR20' ]-value ).
  ENDMETHOD.

  METHOD strings_decoded.
    DATA lv_newline TYPE c LENGTH 1.
    DATA(rs) = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse(
        `[{"A":"x=y;z","B":"line1\nline2","C":"q\"r","D":"back\\slash","E":"中文","F":"\u0041"}]` ).
    cl_abap_unit_assert=>assert_initial( rs-error ).
    DATA(lt_pairs) = rs-rows[ 1 ]-pairs.
    cl_abap_unit_assert=>assert_equals( exp = 'x=y;z'   act = lt_pairs[ name = 'A' ]-value ).
    lv_newline = cl_abap_char_utilities=>newline.
    cl_abap_unit_assert=>assert_equals( exp = |line1{ lv_newline }line2| act = lt_pairs[ name = 'B' ]-value ).
    cl_abap_unit_assert=>assert_equals( exp = 'q"r'      act = lt_pairs[ name = 'C' ]-value ).
    cl_abap_unit_assert=>assert_equals( exp = 'back\slash' act = lt_pairs[ name = 'D' ]-value ).
    cl_abap_unit_assert=>assert_equals( exp = '中文'   act = lt_pairs[ name = 'E' ]-value ).
    cl_abap_unit_assert=>assert_equals( exp = 'A'        act = lt_pairs[ name = 'F' ]-value ).
  ENDMETHOD.

  METHOD numbers_kept_verbatim.
    DATA(rs) = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse(
        `[{"A":1,"B":-3,"C":1.50,"D":1e3,"E":123456789012345678901234567890}]` ).
    cl_abap_unit_assert=>assert_initial( rs-error ).
    DATA(lt_pairs) = rs-rows[ 1 ]-pairs.
    cl_abap_unit_assert=>assert_equals( exp = '1'    act = lt_pairs[ name = 'A' ]-value ).
    cl_abap_unit_assert=>assert_equals( exp = '-3'   act = lt_pairs[ name = 'B' ]-value ).
    cl_abap_unit_assert=>assert_equals( exp = '1.50' act = lt_pairs[ name = 'C' ]-value ).
    cl_abap_unit_assert=>assert_equals( exp = '1e3'  act = lt_pairs[ name = 'D' ]-value ).
    cl_abap_unit_assert=>assert_equals( exp = '123456789012345678901234567890'
                                        act = lt_pairs[ name = 'E' ]-value ).
  ENDMETHOD.

  METHOD bool_and_null.
    DATA(rs) = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `[{"A":true,"B":false,"C":null,"D":""}]` ).
    cl_abap_unit_assert=>assert_initial( rs-error ).
    DATA(lt_pairs) = rs-rows[ 1 ]-pairs.
    cl_abap_unit_assert=>assert_equals( exp = 'X' act = lt_pairs[ name = 'A' ]-value ).
    cl_abap_unit_assert=>assert_initial( lt_pairs[ name = 'B' ]-value ).
    cl_abap_unit_assert=>assert_initial( lt_pairs[ name = 'C' ]-value ).
    cl_abap_unit_assert=>assert_initial( lt_pairs[ name = 'D' ]-value ).
    " 四个字段都要在：空值不等于"没传"（P 模式靠它区分"置空"）
    cl_abap_unit_assert=>assert_equals( exp = 4 act = lines( lt_pairs ) ).
  ENDMETHOD.

  METHOD whitespace_and_bom.
    DATA lv_bom TYPE string.
    DATA(rs) = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( |   \n\t[ \{ "A" : 1 \} ]  | ).
    cl_abap_unit_assert=>assert_initial( rs-error ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = lines( rs-rows ) ).
    cl_abap_unit_assert=>assert_equals( exp = '1' act = rs-rows[ 1 ]-pairs[ name = 'A' ]-value ).

    lv_bom = cl_abap_conv_in_ce=>uccp( 'FEFF' ).
    rs = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( |{ lv_bom }[\{"A":1\}]| ).
    cl_abap_unit_assert=>assert_initial( rs-error ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = lines( rs-rows ) ).
  ENDMETHOD.

  METHOD empty_input.
    " v2 无前缀协议：文本即 T100 原文，不再断言 E:/OK: 前缀
    DATA(rs) = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `` ).
    cl_abap_unit_assert=>assert_true( xsdbool( rs-error CS 'IV_DATA is empty' ) ).
    rs = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `   ` ).
    cl_abap_unit_assert=>assert_true( xsdbool( rs-error CS 'IV_DATA is empty' ) ).
  ENDMETHOD.

  METHOD legacy_format.
    " 旧的 NAME=VALUE; 文本格式不再接受，报错里要明确说出来
    DATA(rs) = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `CHAR20=K1;CHAR50=hello` ).
    cl_abap_unit_assert=>assert_true( xsdbool( rs-error CS 'no longer supported' ) ).
  ENDMETHOD.

  METHOD top_level_scalar.
    DATA(rs) = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `"just a string"` ).
    cl_abap_unit_assert=>assert_true( xsdbool( rs-error CS 'array of row objects' ) ).
    rs = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `123` ).
    cl_abap_unit_assert=>assert_true( xsdbool( rs-error CS 'array of row objects' ) ).
  ENDMETHOD.

  METHOD invalid_json.
    DATA(rs) = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `[{"A":1,}]` ).
    cl_abap_unit_assert=>assert_true( xsdbool( rs-error CS 'not valid JSON' ) ).
    " 顶层值后面拖了东西同样算写坏
    rs = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `[{"A":1}] trailing` ).
    cl_abap_unit_assert=>assert_true( xsdbool( rs-error CS 'not valid JSON' ) ).
    rs = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `[{'A':1}]` ).
    cl_abap_unit_assert=>assert_true( xsdbool( rs-error CS 'not valid JSON' ) ).
  ENDMETHOD.

  METHOD element_not_object.
    DATA(rs) = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `[{"A":1},2]` ).
    cl_abap_unit_assert=>assert_true( xsdbool( rs-error CS 'Row 2 must be a JSON object' ) ).
  ENDMETHOD.

  METHOD empty_row.
    DATA(rs) = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `[{"A":1},{}]` ).
    cl_abap_unit_assert=>assert_true( xsdbool( rs-error CS 'Row 2 must contain at least one field' ) ).
  ENDMETHOD.

  METHOD nested_value.
    DATA(rs) = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `[{"A":{"X":1}}]` ).
    cl_abap_unit_assert=>assert_true( xsdbool( rs-error CS 'Row 1 field A must be scalar' ) ).
    rs = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `[{"A":1},{"B":[1,2]}]` ).
    cl_abap_unit_assert=>assert_true( xsdbool( rs-error CS 'Row 2 field B must be scalar' ) ).
  ENDMETHOD.

  METHOD duplicate_field.
    " 大小写不同、JSON 层面合法，映射到 DDIC 字段后是同一个，按重复报错
    DATA(rs) = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `[{"A":1,"a":2}]` ).
    cl_abap_unit_assert=>assert_true( xsdbool( rs-error CS 'Row 1 duplicate field A' ) ).
  ENDMETHOD.

  METHOD empty_key.
    DATA(rs) = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `[{"A":1,"":2}]` ).
    cl_abap_unit_assert=>assert_true( xsdbool( rs-error CS 'Row 1 has an empty field name' ) ).
  ENDMETHOD.

  METHOD no_rows.
    " 空数组语法上合法，由 writer 决定怎么报
    DATA(rs) = NEW zcl_dyn_json_rows( )->zif_dyn_row_source~parse( `[]` ).
    cl_abap_unit_assert=>assert_initial( rs-error ).
    cl_abap_unit_assert=>assert_initial( rs-rows ).
  ENDMETHOD.

  METHOD reentrant_parse_clean.
    " 回归（评审 2026-12-15 P1）：同实例连续 parse 不得携带前轮状态——
    " 成功接成功不叠行，失败接成功不带残留行
    DATA(lo_src) = NEW zcl_dyn_json_rows( ).
    DATA(rs1) = lo_src->zif_dyn_row_source~parse( `[{"A":1}]` ).
    cl_abap_unit_assert=>assert_initial( rs1-error ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = lines( rs1-rows ) ).

    DATA(rs2) = lo_src->zif_dyn_row_source~parse( `[{"B":2}]` ).
    cl_abap_unit_assert=>assert_initial( rs2-error ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = lines( rs2-rows ) ).
    cl_abap_unit_assert=>assert_equals( exp = '2' act = rs2-rows[ 1 ]-pairs[ name = 'B' ]-value ).

    DATA(rs3) = lo_src->zif_dyn_row_source~parse( `[{"C":1},2]` ).
    cl_abap_unit_assert=>assert_not_initial( rs3-error ).

    DATA(rs4) = lo_src->zif_dyn_row_source~parse( `[{"D":4}]` ).
    cl_abap_unit_assert=>assert_initial( rs4-error ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = lines( rs4-rows ) ).
    cl_abap_unit_assert=>assert_equals( exp = '4' act = rs4-rows[ 1 ]-pairs[ name = 'D' ]-value ).
  ENDMETHOD.
ENDCLASS.
