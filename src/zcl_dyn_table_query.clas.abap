CLASS zcl_dyn_table_query DEFINITION
  PUBLIC
  FINAL
  CREATE PRIVATE.

  PUBLIC SECTION.
*----------------------------------------------------------------------*
* 查询编排器（FINAL，依赖注入）：表名 + 字段子集 + 自由 WHERE + 分页，
* 结果 JSON（大写键）。v1 六步流水保留，依赖换注入（D5）。
*
*   流程：表名（600）-> 规则准入（607 白名单 / 608 黑名单 / 610 自引用，
*   通配 + deny 优先 + 清空=关闸在 RULE 层）-> S_TABU_DIS 03（609，D7
*   新增）-> 表存在（601）-> 结构（605）-> 字段子集（602/603）->
*   元数据回填 -> QUERY_MAX_ROW 收口 -> 动态 SELECT（604）-> JSON。
*
*   IV_WHERE：原样进动态 WHERE 的单个 SQL 片段（D4，替代 v1 OPTIONS
*   多行拼接）；不做语法/语义过滤，可查面由规则表决定。
*   分页：OFFSET 需 ORDER BY；全量列用 ORDER BY PRIMARY KEY，列子集用
*   "主键列 + 所选列"（D9 分页稳定排序，去重保序）。
*   QUERY_MAX_ROW（D9）：按表收口只降不升；0 = 默认 100000。
*
*   信封 ZDYN_S_RESULT：成功 success=X + msg_no(611) + count=返回行数
*   + log_id；失败 success=空 + msg_no + message（v1 的 ERROR-JSON 废除，
*   失败时 ev_data 为空）。测试矩阵：白/黑名单、自引用、上限收口、
*   稳定排序 —— SQL/JSON 落库行为留阶段 8 系统冒烟。
*----------------------------------------------------------------------*
    " IV_ROWCOUNT=0 时的默认行数上限
    CONSTANTS c_default_max TYPE i VALUE 100000.

    CLASS-METHODS create
      IMPORTING io_meta            TYPE REF TO zif_dyn_table_meta OPTIONAL
                io_rules           TYPE REF TO zif_dyn_rule_source OPTIONAL
                io_auth            TYPE REF TO zif_dyn_authority OPTIONAL
                io_audit           TYPE REF TO zif_dyn_audit OPTIONAL
      RETURNING VALUE(ro_instance) TYPE REF TO zcl_dyn_table_query.

    METHODS query
      IMPORTING iv_table      TYPE tabname
                iv_no_data    TYPE abap_boolean DEFAULT abap_false
                iv_rowskips   TYPE i DEFAULT 0
                iv_rowcount   TYPE i DEFAULT 0
                iv_where      TYPE string OPTIONAL
                it_fieldnames TYPE zdyn_t_fieldname OPTIONAL
      EXPORTING es_result     TYPE zdyn_s_result
                ev_data       TYPE string
                et_fields     TYPE zdyn_t_field_meta.

    " 分页稳定排序（D9，公开可测）：主键列在前、所选列去重续后
    METHODS build_order_by
      IMPORTING it_key      TYPE zif_dyn_table_meta=>tt_key_fields
                it_selected TYPE string_table
      RETURNING VALUE(rt_order) TYPE string_table.

    " 行数上限收口（公开可测）：请求值（0=默认）与按表 QUERY_MAX_ROW 取小
    METHODS compute_limit
      IMPORTING iv_rowcount    TYPE i
                iv_query_max   TYPE i
      RETURNING VALUE(rv_up)   TYPE i.

  PRIVATE SECTION.
    TYPES: BEGIN OF ty_names,
             name TYPE string,
           END OF ty_names.
    TYPES tt_names TYPE STANDARD TABLE OF string WITH DEFAULT KEY.

    DATA: mo_meta  TYPE REF TO zif_dyn_table_meta,
          mo_rules TYPE REF TO zif_dyn_rule_source,
          mo_auth  TYPE REF TO zif_dyn_authority,
          mo_audit TYPE REF TO zif_dyn_audit.

    METHODS constructor
      IMPORTING io_meta  TYPE REF TO zif_dyn_table_meta OPTIONAL
                io_rules TYPE REF TO zif_dyn_rule_source OPTIONAL
                io_auth  TYPE REF TO zif_dyn_authority OPTIONAL
                io_audit TYPE REF TO zif_dyn_audit OPTIONAL.

    " 列解析只解析不渲染（先例：RULE_SOURCE/AUTHORITY——文本由编排器
    " 经 fail 渲染）：602 带字段名+表名（ev_v1/ev_v2），603 带异常文本
    " （ev_v1）
    METHODS resolve_fields
      IMPORTING io_struct      TYPE REF TO cl_abap_structdescr
                iv_table       TYPE tabname
                it_fieldnames  TYPE zdyn_t_fieldname
      EXPORTING et_names       TYPE tt_names
                eo_struct      TYPE REF TO cl_abap_structdescr
                et_cols        TYPE tt_names
                ev_no          TYPE symsgno
                ev_v1          TYPE string
                ev_v2          TYPE string.

    METHODS fill_meta
      IMPORTING io_struct       TYPE REF TO cl_abap_structdescr
                it_names        TYPE tt_names
      RETURNING VALUE(rt_fields) TYPE zdyn_t_field_meta.

    METHODS flatten_components
      IMPORTING io_struct       TYPE REF TO cl_abap_structdescr
      RETURNING VALUE(rt_comps) TYPE cl_abap_structdescr=>component_table.

    METHODS select_data
      IMPORTING iv_table   TYPE tabname
                io_line_type TYPE REF TO cl_abap_structdescr
                iv_where   TYPE string
                it_cols    TYPE tt_names
                it_order   TYPE tt_names
                iv_skip    TYPE i
                iv_up      TYPE i
      EXPORTING ev_error   TYPE string
                er_data    TYPE REF TO data.

    METHODS rows_to_json
      IMPORTING ir_data        TYPE REF TO data
      RETURNING VALUE(rv_json) TYPE string.

    METHODS fail
      IMPORTING iv_no     TYPE symsgno
                iv_v1     TYPE any OPTIONAL
                iv_v2     TYPE any OPTIONAL
                iv_detail TYPE clike OPTIONAL
      CHANGING  cs_result TYPE zdyn_s_result.
ENDCLASS.



CLASS zcl_dyn_table_query IMPLEMENTATION.


  METHOD create.
    ro_instance = NEW zcl_dyn_table_query( io_meta  = io_meta
                                           io_rules = io_rules
                                           io_auth  = io_auth
                                           io_audit = io_audit ).
  ENDMETHOD.


  METHOD constructor.
    mo_meta = io_meta.
    mo_rules = io_rules.
    mo_auth = io_auth.
    mo_audit = io_audit.
    IF mo_meta IS NOT BOUND.
      mo_meta = NEW zcl_dyn_meta_ddic( ).
    ENDIF.
    IF mo_rules IS NOT BOUND.
      mo_rules = NEW zcl_dyn_rule_db( ).
    ENDIF.
    IF mo_auth IS NOT BOUND.
      mo_auth = NEW zcl_dyn_auth_sap( ).
    ENDIF.
    IF mo_audit IS NOT BOUND.
      mo_audit = NEW zcl_dyn_audit_bal( ).
    ENDIF.
  ENDMETHOD.


  METHOD query.
    DATA: lo_tab   TYPE REF TO cl_abap_structdescr,
          lo_line  TYPE REF TO cl_abap_structdescr,
          lr_data  TYPE REF TO data,
          lt_names TYPE tt_names,
          lt_cols  TYPE tt_names,
          lt_key   TYPE zif_dyn_table_meta=>tt_key_fields,
          lt_order TYPE tt_names,
          lv_err   TYPE string,
          lv_no    TYPE symsgno,
          lv_table TYPE tabname,
          lv_up    TYPE i,
          lv_skip  TYPE i,
          lv_v1    TYPE string,
          lv_v2    TYPE string,
          lv_authgrp TYPE dd02l-authclass.
    FIELD-SYMBOLS <lt_tab> TYPE STANDARD TABLE.
    CLEAR: es_result, ev_data, et_fields.
    " 入口完整载荷留痕（检查点组 ZDYN_CONTROL，SAAB/API 按需开；默认 OFF = 无操作）
    LOG-POINT ID zdyn_control SUBKEY 'QUERY' FIELDS iv_table iv_no_data iv_rowskips iv_rowcount iv_where.

    " 1. 表名
    lv_table = to_upper( iv_table ).
    IF lv_table IS INITIAL.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_q_table_empty CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.

    " 2. 规则准入（通配 + 黑白名单 + 自引用一步在 RULE 层）
    DATA(lv_allowed) = mo_rules->check_query_allowed( EXPORTING iv_table = lv_table
                                                      IMPORTING ev_no    = lv_no ).
    IF lv_allowed = abap_false.
      fail( EXPORTING iv_no = lv_no CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.

    " 3. 表存在 + 授权组（601）-> S_TABU_DIS 03（609，D7 新增）
    DATA(ls_meta) = mo_meta->get_table_meta( lv_table ).
    IF ls_meta-exists <> abap_true.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_q_table_missing
            iv_v1 = lv_table CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    " D11：query 允许 TRANSP + VIEW（writer 仅 TRANSP）
    IF ls_meta-tabclass <> 'TRANSP' AND ls_meta-tabclass <> 'VIEW'.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_q_not_transp
            iv_v1 = lv_table iv_v2 = ls_meta-tabclass CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    lv_authgrp = ls_meta-authgrp.
    IF mo_auth->check_tabu_read( lv_authgrp ) = abap_false.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_q_tabu_read_missing
            iv_v1 = lv_authgrp CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.

    " BAL 审计入口
    es_result-log_id = mo_audit->log_call( iv_tool          = 'QUERY'
                                           iv_params_summary = |{ lv_table }| ).

    " 4. 结构（RTTI；失败 -> 605，meta 文本作 detail）
    lo_tab = mo_meta->get_struct_descr( EXPORTING iv_table = lv_table IMPORTING ev_error = lv_err ).
    IF lv_err IS NOT INITIAL.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_q_rtti_failed
            iv_v1 = lv_table iv_detail = lv_err CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.

    " 5. 列解析（子集 / 全量；602 字段不存在 / 603 子集结构失败）
    resolve_fields( EXPORTING io_struct     = lo_tab
                              iv_table      = lv_table
                              it_fieldnames = it_fieldnames
                    IMPORTING et_names      = lt_names
                              eo_struct     = lo_line
                              et_cols       = lt_cols
                              ev_no         = lv_no
                              ev_v1         = lv_v1
                              ev_v2         = lv_v2 ).
    IF lv_no <> '000'.
      " 渲染统一在 fail（602 带字段/表名；603 带异常文本）
      fail( EXPORTING iv_no = lv_no iv_v1 = lv_v1 iv_v2 = lv_v2 CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.

    " 6. 元数据回填（NO_DATA 模式也回填；DDIC 文本取自原表结构）
    et_fields = fill_meta( io_struct = lo_tab it_names = lt_names ).

    " 7. NO_DATA：只回元数据，数据为空数组
    IF iv_no_data = abap_true.
      ev_data = '[]'.
      es_result-success = abap_true.
      es_result-msg_no = zif_dyn_msg_no=>c_no_q_ok.
      es_result-message = zcl_dyn_message=>success( iv_no = zif_dyn_msg_no=>c_no_q_ok iv_v1 = 0 ).
      RETURN.
    ENDIF.

    " 8. 行数收口（QUERY_MAX_ROW 只降不升）+ 稳定排序（D9）
    DATA(lv_qmax) = mo_rules->get_query_max( lv_table ).
    lv_up = compute_limit( iv_rowcount = iv_rowcount iv_query_max = lv_qmax ).
    lv_skip = iv_rowskips.
    IF lv_skip < 0.
      lv_skip = 0.
    ENDIF.
    lt_key = mo_meta->get_key_fields( lv_table ).
    lt_order = build_order_by( it_key = lt_key it_selected = lt_cols ).

    " 9. 动态 SELECT（分页在数据库端）+ JSON
    select_data( EXPORTING iv_table     = lv_table
                           io_line_type = lo_line
                           iv_where     = iv_where
                           it_cols      = lt_cols
                           it_order     = lt_order
                           iv_skip      = lv_skip
                           iv_up        = lv_up
                 IMPORTING ev_error     = lv_err
                           er_data      = lr_data ).
    IF lv_err IS NOT INITIAL.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_q_select_failed
            iv_v1 = lv_table iv_detail = lv_err CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    ev_data = rows_to_json( lr_data ).

    " 10. 信封
    es_result-success = abap_true.
    es_result-msg_no = zif_dyn_msg_no=>c_no_q_ok.
    ASSIGN lr_data->* TO <lt_tab>.
    es_result-count = lines( <lt_tab> ).
    es_result-message = zcl_dyn_message=>success( iv_no = zif_dyn_msg_no=>c_no_q_ok
                                                  iv_v1 = es_result-count ).
  ENDMETHOD.


  METHOD build_order_by.
    " 主键列在前 + 所选列去重续后：同一子集翻页间排序稳定（D9）
    LOOP AT it_key ASSIGNING FIELD-SYMBOL(<ls_key>).
      APPEND <ls_key>-fieldname TO rt_order.
    ENDLOOP.
    LOOP AT it_selected ASSIGNING FIELD-SYMBOL(<lv_col>).
      READ TABLE rt_order WITH KEY table_line = <lv_col> TRANSPORTING NO FIELDS.
      IF sy-subrc <> 0.
        APPEND <lv_col> TO rt_order.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD compute_limit.
    " 请求行数（0 = 默认 100000）与按表 QUERY_MAX_ROW 取小（只降不升）
    rv_up = iv_rowcount.
    IF rv_up <= 0.
      rv_up = c_default_max.
    ENDIF.
    IF iv_query_max > 0 AND iv_query_max < rv_up.
      rv_up = iv_query_max.
    ENDIF.
  ENDMETHOD.


  METHOD resolve_fields.
    CLEAR: et_names, eo_struct, et_cols, ev_no, ev_v1, ev_v2.
    eo_struct = io_struct.

    DATA lt_comps TYPE cl_abap_structdescr=>component_table.

    LOOP AT it_fieldnames ASSIGNING FIELD-SYMBOL(<lv_in>).
      DATA(lv_field) = to_upper( CONV string( <lv_in> ) ).
      CONDENSE lv_field.
      IF lv_field IS NOT INITIAL.
        APPEND lv_field TO et_names.
      ENDIF.
    ENDLOOP.

    IF et_names IS INITIAL.
      RETURN. " 全量：结构体即原表结构，无列清单
    ENDIF.

    " 递归展开，使带 INCLUDE 子结构的表（HR 表/标准表普遍带）也能匹配字段
    DATA(lt_all) = flatten_components( io_struct ).
    LOOP AT et_names INTO lv_field.
      READ TABLE lt_all ASSIGNING FIELD-SYMBOL(<comp>) WITH KEY name = lv_field.
      IF sy-subrc <> 0.
        " et_names 正被遍历，不可清自身；只清产物并报错返回
        CLEAR: eo_struct, et_cols.
        ev_no = zif_dyn_msg_no=>c_no_q_field_unknown.
        ev_v1 = lv_field.
        ev_v2 = iv_table.
        RETURN.
      ENDIF.
      APPEND <comp> TO lt_comps.
    ENDLOOP.
    TRY.
        eo_struct = cl_abap_structdescr=>create( lt_comps ).
      CATCH cx_root INTO DATA(lx).
        CLEAR: eo_struct, et_cols.
        ev_no = zif_dyn_msg_no=>c_no_q_subset_failed.
        ev_v1 = lx->get_text( ).
    ENDTRY.
  ENDMETHOD.


  METHOD fill_meta.
    " DDIC 元数据必须取自原表结构。get_ddic_field_list 对非 DDIC 类型
    " 触发不可捕获的经典异常 NO_DDIC_TYPE（CATCH cx_root 接不住，
    " a4h/816 实测），必须先 is_ddic_type( ) 守卫——测试替身的本地
    " 结构无 DDIC，et_fields 为空即预期
    IF io_struct->is_ddic_type( ) = abap_false.
      RETURN.
    ENDIF.
    DATA lt_ddic TYPE ddfields.
    TRY.
        lt_ddic = io_struct->get_ddic_field_list( p_including_substructres = abap_true ).
      CATCH cx_root.
        CLEAR lt_ddic.
    ENDTRY.
    LOOP AT lt_ddic ASSIGNING FIELD-SYMBOL(<dfies>).
      IF it_names IS NOT INITIAL.
        READ TABLE it_names WITH KEY table_line = <dfies>-fieldname TRANSPORTING NO FIELDS.
        IF sy-subrc <> 0.
          CONTINUE.
        ENDIF.
      ENDIF.
      READ TABLE rt_fields ASSIGNING FIELD-SYMBOL(<fld_out>) WITH KEY fieldname = <dfies>-fieldname.
      IF sy-subrc <> 0.
        APPEND VALUE #( fieldname  = <dfies>-fieldname
                        key        = <dfies>-keyflag
                        inttype    = <dfies>-inttype
                        length     = <dfies>-leng
                        fieldtext  = <dfies>-fieldtext ) TO rt_fields.
      ELSEIF <fld_out>-length IS INITIAL AND <dfies>-leng IS NOT INITIAL.
        " get_ddic_field_list 可能对同一字段返回多行（首行空值）——非空行覆盖
        <fld_out>-key       = <dfies>-keyflag.
        <fld_out>-inttype   = <dfies>-inttype.
        <fld_out>-length    = <dfies>-leng.
        <fld_out>-fieldtext = <dfies>-fieldtext.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD flatten_components.
    " 递归展开嵌套结构（INCLUDE 在 RTTI 里呈现为 kind=struct 的组件）
    LOOP AT io_struct->get_components( ) ASSIGNING FIELD-SYMBOL(<comp>).
      IF <comp>-type->kind = cl_abap_typedescr=>kind_struct.
        DATA(lo_sub) = CAST cl_abap_structdescr( <comp>-type ).
        APPEND LINES OF flatten_components( lo_sub ) TO rt_comps.
      ELSE.
        APPEND <comp> TO rt_comps.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD select_data.
    CLEAR: ev_error, er_data.
    FIELD-SYMBOLS <lt_tab> TYPE STANDARD TABLE.
    DATA lo_table TYPE REF TO cl_abap_tabledescr.
    DATA lx_err TYPE REF TO cx_root.
    TRY.
        lo_table = cl_abap_tabledescr=>create( p_line_type  = io_line_type
                                               p_table_kind = cl_abap_tabledescr=>tablekind_std ).
        CREATE DATA er_data TYPE HANDLE lo_table.
      CATCH cx_root INTO lx_err.
        ev_error = lx_err->get_text( ).
        RETURN.
    ENDTRY.
    ASSIGN er_data->* TO <lt_tab>.
    " abaplint 对 OFFSET @param 不记读：显式本地化（语义同 v1 行数归一）
    DATA lv_skip TYPE i.
    lv_skip = iv_skip.
    TRY.
        IF it_cols IS INITIAL.
          IF iv_where IS INITIAL.
            SELECT * FROM (iv_table)
              ORDER BY PRIMARY KEY
              INTO CORRESPONDING FIELDS OF TABLE @<lt_tab>
              UP TO @iv_up ROWS OFFSET @lv_skip.
          ELSE.
            SELECT * FROM (iv_table)
              WHERE (iv_where)
              ORDER BY PRIMARY KEY
              INTO CORRESPONDING FIELDS OF TABLE @<lt_tab>
              UP TO @iv_up ROWS OFFSET @lv_skip.
          ENDIF.
        ELSE.
          IF iv_where IS INITIAL.
            SELECT (it_cols) FROM (iv_table)
              ORDER BY (it_order)
              INTO CORRESPONDING FIELDS OF TABLE @<lt_tab>
              UP TO @iv_up ROWS OFFSET @lv_skip.
          ELSE.
            SELECT (it_cols) FROM (iv_table)
              WHERE (iv_where)
              ORDER BY (it_order)
              INTO CORRESPONDING FIELDS OF TABLE @<lt_tab>
              UP TO @iv_up ROWS OFFSET @lv_skip.
          ENDIF.
        ENDIF.
      CATCH cx_root INTO lx_err.
        " WHERE 片段语法错 / 超时等都在这里现形
        CLEAR er_data.
        ev_error = lx_err->get_text( ).
    ENDTRY.
  ENDMETHOD.


  METHOD rows_to_json.
    FIELD-SYMBOLS <lt_tab> TYPE STANDARD TABLE.
    ASSIGN ir_data->* TO <lt_tab>.
    " 不传 pretty_name：保留原始字段名（大写）
    rv_json = /ui2/cl_json=>serialize( data     = <lt_tab>
                                       compress = abap_true ).
  ENDMETHOD.


  METHOD fail.
    " 信封失败形态唯一事实源在 ZCL_DYN_MESSAGE（评审 2026-12-15 P3）
    zcl_dyn_message=>fill_error( EXPORTING iv_no     = iv_no
                                           iv_v1     = iv_v1
                                           iv_v2     = iv_v2
                                           iv_detail = iv_detail
                                 CHANGING  cs_result = cs_result ).
  ENDMETHOD.
ENDCLASS.

