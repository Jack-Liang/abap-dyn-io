CLASS lcl_writer_stub DEFINITION INHERITING FROM zcl_dyn_table_writer.
  PUBLIC SECTION.
    DATA: mv_active TYPE abap_bool,
          mv_max    TYPE i,
          mv_until  TYPE d.
    METHODS set_rule
      IMPORTING iv_active TYPE abap_bool DEFAULT abap_true
                iv_max    TYPE i DEFAULT 10000
                iv_until  TYPE d DEFAULT '00000000'.
  PROTECTED SECTION.
    METHODS read_policy REDEFINITION.
ENDCLASS.

CLASS lcl_writer_stub IMPLEMENTATION.
  METHOD set_rule.
    mv_active = iv_active.
    mv_max    = iv_max.
    mv_until  = iv_until.
  ENDMETHOD.
  METHOD read_policy.
    ev_exist       = abap_true.
    ev_active      = mv_active.
    ev_max_row     = mv_max.
    ev_valid_until = mv_until.
  ENDMETHOD.
ENDCLASS.

CLASS ltcl_dyn_table_writer DEFINITION FINAL
  FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.
  PRIVATE SECTION.
    " 全部走公开入口 write( ) + IV_TEST='X'（dry run，不写库）。
    " JSON 字面量用反引号：|...| 模板会把 {} 当表达式分隔符
    CONSTANTS c_tab TYPE tabname VALUE 'ZTABL00001'.
    CONSTANTS c_row TYPE string VALUE `[{"CHAR20":"K"}]`.
    DATA mo_w TYPE REF TO lcl_writer_stub.
    METHODS setup.
    METHODS bad_mode FOR TESTING.
    METHODS empty_table FOR TESTING.
    METHODS empty_data FOR TESTING.
    METHODS policy_off FOR TESTING.
    METHODS policy_expired FOR TESTING.
    METHODS legacy_format FOR TESTING.
    METHODS invalid_json FOR TESTING.
    METHODS top_level_scalar FOR TESTING.
    METHODS row_not_object FOR TESTING.
    METHODS nested_value FOR TESTING.
    METHODS duplicate_field FOR TESTING.
    METHODS unknown_field FOR TESTING.
    METHODS long_field_name FOR TESTING.
    METHODS key_empty FOR TESTING.
    METHODS row_limit FOR TESTING.
    METHODS type_reject FOR TESTING.
    METHODS no_rows FOR TESTING.
    METHODS dry_run_ok FOR TESTING.
    METHODS dry_run_single_object FOR TESTING.
    METHODS dry_run_value_types FOR TESTING.
    METHODS p_dry_run FOR TESTING.
ENDCLASS.

CLASS ltcl_dyn_table_writer IMPLEMENTATION.
  METHOD setup.
    CREATE OBJECT mo_w.
    mo_w->set_rule( ).
  ENDMETHOD.
  METHOD bad_mode.
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'X' iv_data = c_row iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'invalid IV_MODE' ) ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CP 'E:*' ) ).
  ENDMETHOD.
  METHOD empty_table.
    DATA(ls) = mo_w->write( iv_table = '' iv_mode = 'M' iv_data = c_row iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'IV_TABLE is empty' ) ).
  ENDMETHOD.
  METHOD empty_data.
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'M' iv_data = '' iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'IV_DATA is empty' ) ).
  ENDMETHOD.
  METHOD policy_off.
    mo_w->set_rule( iv_active = abap_false ).
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'M' iv_data = c_row iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'switched off' ) ).
  ENDMETHOD.
  METHOD policy_expired.
    mo_w->set_rule( iv_until = '20200101' ).
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'M' iv_data = c_row iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'expired' ) ).
  ENDMETHOD.
  METHOD legacy_format.
    " 旧的 NAME=VALUE; 文本格式不再接受，报错里要明确说出来
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'M'
                            iv_data = 'CHAR20=K1;CHAR50=hello' iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'no longer supported' ) ).
    ls = mo_w->write( iv_table = c_tab iv_mode = 'M' iv_data = 'CHAR20K1' iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'no longer supported' ) ).
  ENDMETHOD.
  METHOD invalid_json.
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'M' iv_data = `[{"CHAR20":"K1",}]`
                            iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'not valid JSON' ) ).
    ls = mo_w->write( iv_table = c_tab iv_mode = 'M' iv_data = `[{'CHAR20':'K1'}]` iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'not valid JSON' ) ).
  ENDMETHOD.
  METHOD top_level_scalar.
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'M' iv_data = `"CHAR20=K1"` iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'array of row objects' ) ).
  ENDMETHOD.
  METHOD row_not_object.
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'M' iv_data = `[{"CHAR20":"K1"},2]`
                            iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'Row 2 must be a JSON object' ) ).
  ENDMETHOD.
  METHOD nested_value.
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'M' iv_data = `[{"CHAR20":{"X":1}}]`
                            iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'Row 1 field CHAR20 must be scalar' ) ).
  ENDMETHOD.
  METHOD duplicate_field.
    " 大小写不同、JSON 层面合法，映射到 DDIC 字段后是同一个，按重复报错
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'M' iv_data = `[{"CHAR20":"A","char20":"B"}]`
                            iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'Row 1 duplicate field CHAR20' ) ).
  ENDMETHOD.
  METHOD unknown_field.
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'M'
                            iv_data = `[{"CHAR20":"K1","NOPE":1}]` iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'Row 1 table ZTABL00001 has no field NOPE' ) ).
  ENDMETHOD.
  METHOD long_field_name.
    " 超过 30 位的键：ASSIGN COMPONENT 直接找不到，不会截断后碰巧匹配
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'M'
                            iv_data = `[{"CHAR20XXXXXXXXXXXXXXXXXXXXXXXXXXXXXX":"K1"}]` iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'has no field' ) ).
  ENDMETHOD.
  METHOD key_empty.
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'M' iv_data = `[{"CHAR50":"x"}]` iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'key field CHAR20 is empty' ) ).
  ENDMETHOD.
  METHOD row_limit.
    mo_w->set_rule( iv_max = 1 ).
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'M'
                            iv_data = `[{"CHAR20":"K1"},{"CHAR20":"K2"}]` iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'too many rows' ) ).
  ENDMETHOD.
  METHOD type_reject.
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'M'
                            iv_data = `[{"CHAR20":"K1","INT4":"abc"}]` iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'rejected by type' ) ).
  ENDMETHOD.
  METHOD no_rows.
    " 空数组语法上合法，到了 writer 这里才算"没有有效数据行"
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'M' iv_data = `[]` iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CS 'no valid data row parsed' ) ).
    cl_abap_unit_assert=>assert_initial( ls-count ).
  ENDMETHOD.
  METHOD dry_run_ok.
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'M'
                            iv_data = `[{"CHAR20":"K1","CHAR50":"hello"}]` iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CP 'OK: Dry run*' ) ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = ls-count ).
  ENDMETHOD.
  METHOD dry_run_single_object.
    " 顶层单个行对象 = 一行
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'M'
                            iv_data = `{"CHAR20":"K1","CHAR50":"x"}` iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CP 'OK: Dry run*' ) ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = ls-count ).
  ENDMETHOD.
  METHOD dry_run_value_types.
    " 数字（整数/小数/长整数）、布尔、null、带分隔符和转义的字符串都能落到字段上
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'M'
                            iv_data = `[{"CHAR20":"K=1;","INT4":17,"char50":"a\"b\\c\n中文"}]`
                            iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CP 'OK: Dry run*' ) ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = ls-count ).
  ENDMETHOD.
  METHOD p_dry_run.
    DATA(ls) = mo_w->write( iv_table = c_tab iv_mode = 'P'
                            iv_data = `[{"CHAR20":"K1","INT4":9}]` iv_test = 'X' ).
    cl_abap_unit_assert=>assert_true( xsdbool( ls-msg CP 'OK: Dry run*' ) ).
    cl_abap_unit_assert=>assert_equals( exp = 1 act = ls-count ).
  ENDMETHOD.
ENDCLASS.
