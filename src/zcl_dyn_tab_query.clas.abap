CLASS zcl_dyn_tab_query DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.

    "! 通用动态表查询：表名 + 字段子集（空 = 全量）+ WHERE 片段 + 行数
    "! 限制，结果行转 JSON（大写键）。RFC 壳为 ZFM_DYN_TAB_QUERY（ZAI_DYN），
    "! FM 只做参数转发。错误文本一律取自
    "! 消息类 ZDYN_MSG 600-608（MESSAGE ... INTO），不拼字符串。
    "! QUERY 只做编排；具体步骤在 PRIVATE SECTION：get_table_structure /
    "! resolve_fields / fill_meta / build_where / select_data / rows_to_json，
    "! 每步职责单一；本地测试类只走公开入口 query( )。
    TYPES: tt_options TYPE STANDARD TABLE OF /sapds/rfc_db_opt WITH DEFAULT KEY,
           tt_fields  TYPE STANDARD TABLE OF zdyn_rfc_db_fld WITH DEFAULT KEY.

    "! 查询主入口（RFC 壳直调）：编排 PRIVATE 六步流水，见各步骤 doc。
    CLASS-METHODS query
      IMPORTING
        query_table TYPE dd02l-tabname
        no_data     TYPE sonv-flag DEFAULT space
        rowskips    TYPE i DEFAULT 0
        rowcount    TYPE i DEFAULT 0
        it_options  TYPE tt_options OPTIONAL
        it_fields   TYPE tt_fields OPTIONAL
      EXPORTING
        ev_data     TYPE string
        et_fields   TYPE tt_fields.
  PRIVATE SECTION.

    TYPES: tt_names TYPE STANDARD TABLE OF string WITH DEFAULT KEY,
           tt_where TYPE STANDARD TABLE OF string WITH DEFAULT KEY,
           BEGIN OF ts_error,
             error TYPE string,
           END OF ts_error.

    "! 步骤 1：表名归一化 + DDIC 存在性 + RTTI 结构描述符（错误走
    "! ev_error，不抛异常）。
    CLASS-METHODS get_table_structure
      IMPORTING iv_tabname TYPE clike
      EXPORTING ev_error   TYPE string
                eo_struct  TYPE REF TO cl_abap_structdescr.

    "! 步骤 2：IT_FIELDS -> 请求列名/子集结构体/列级 SELECT 列清单
    "! （空 = 全量）。
    CLASS-METHODS resolve_fields
      IMPORTING io_struct TYPE REF TO cl_abap_structdescr
                it_fields TYPE tt_fields
      EXPORTING et_names  TYPE tt_names
                eo_struct TYPE REF TO cl_abap_structdescr
                et_cols   TYPE tt_names
                ev_error  TYPE string.

    "! 步骤 2a：递归展开嵌套结构/INCLUDE 子结构，返回扁平组件清单
    "! （7.52 的 GET_COMPONENTS 无 p_include_substructres 参数，只能
    "! 手工递归）。
    CLASS-METHODS flatten_components
      IMPORTING io_struct TYPE REF TO cl_abap_structdescr
      RETURNING VALUE(rt_comps) TYPE cl_abap_structdescr=>component_table.

    "! 步骤 3：ET_FIELDS 元数据（DDIC 信息取自原始表结构，NO_DATA
    "! 模式也回填）。
    CLASS-METHODS fill_meta
      IMPORTING io_struct       TYPE REF TO cl_abap_structdescr
                it_names        TYPE tt_names
      RETURNING VALUE(rt_fields) TYPE tt_fields.

    "! 步骤 4：IT_OPTIONS -> WHERE 片段表（去首尾空白、删空行）。
    CLASS-METHODS build_where
      IMPORTING it_options      TYPE tt_options
      RETURNING VALUE(rt_where) TYPE tt_where.

    "! 步骤 5：动态 SELECT，列级/全量 + UP TO n ROWS OFFSET m ROWS
    "! （服务端原生分页）。
    CLASS-METHODS select_data
      IMPORTING iv_tabname   TYPE clike
                io_line_type TYPE REF TO cl_abap_structdescr
                it_where     TYPE tt_where
                it_cols      TYPE tt_names
                iv_skip      TYPE i
                iv_max       TYPE i
      EXPORTING ev_error     TYPE string
                er_data      TYPE REF TO data.

    "! 步骤 6：行表 -> JSON（不传 pretty_name：保留大写字段名）。
    CLASS-METHODS rows_to_json
      IMPORTING ir_data        TYPE REF TO data
      RETURNING VALUE(rv_json) TYPE string.

ENDCLASS.



CLASS ZCL_DYN_TAB_QUERY IMPLEMENTATION.


  METHOD build_where.
    LOOP AT it_options ASSIGNING FIELD-SYMBOL(<opt>).
      APPEND <opt>-text TO rt_where.
    ENDLOOP.
    LOOP AT rt_where ASSIGNING FIELD-SYMBOL(<fs>).
      CONDENSE <fs>.
    ENDLOOP.
    DELETE rt_where WHERE table_line IS INITIAL.
  ENDMETHOD.


  METHOD fill_meta.
    " DDIC 元数据必须取自原始表描述符（DDIC 类型）；动态创建的子集结构体上
    " 调 get_ddic_field_list 会触发不可捕获的经典异常 NO_DDIC_TYPE。
    DATA lt_ddic TYPE ddfields.
    TRY.
        lt_ddic = io_struct->get_ddic_field_list( p_including_substructres = abap_true ).
      CATCH cx_root.
        CLEAR lt_ddic.
    ENDTRY.
    LOOP AT lt_ddic ASSIGNING FIELD-SYMBOL(<dfies>).
      IF it_names IS NOT INITIAL.
        " 字段子集：只回填请求的字段元数据
        READ TABLE it_names WITH KEY table_line = <dfies>-fieldname TRANSPORTING NO FIELDS.
        IF sy-subrc <> 0.
          CONTINUE.
        ENDIF.
      ENDIF.
      READ TABLE rt_fields ASSIGNING FIELD-SYMBOL(<fld_out>) WITH KEY fieldname = <dfies>-fieldname.
      IF sy-subrc <> 0.
        APPEND VALUE #( fieldname = <dfies>-fieldname
                        length    = <dfies>-leng
                        type      = <dfies>-inttype
                        key      = <dfies>-keyflag
                        fieldtext = <dfies>-fieldtext ) TO rt_fields.
      ELSEIF <fld_out>-length IS INITIAL AND <dfies>-leng IS NOT INITIAL.
        " get_ddic_field_list 可能对同一字段返回多行（首行空值）——用非空行覆盖
        <fld_out>-length    = <dfies>-leng.
        <fld_out>-type      = <dfies>-inttype.
        <fld_out>-key      = <dfies>-keyflag.
        <fld_out>-fieldtext = <dfies>-fieldtext.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD get_table_structure.
    CLEAR: ev_error, eo_struct.

    DATA lv_name TYPE string.
    lv_name = iv_tabname.
    lv_name = to_upper( lv_name ).
    CONDENSE lv_name.
    IF lv_name IS INITIAL.
      MESSAGE e600(zdyn_msg) INTO ev_error.
      RETURN.
    ENDIF.
    " 白名单+黑名单守卫（审查第二批 P0-11；2026-11-12 用户指令升级白+黑）：
    " 本 FM 的 OPTIONS 是原样进动态 WHERE 的通用查询面，不圈表名等于把
    " USR02/T000/任意激活表开放给 RFC 调用方。规则表 ZDYN_TAB_RULES（与
    " writer 的写白名单合为一表）是唯一事实源：QUERY_ALLOW='X' 为白名单放行、
    " QUERY_DENY='X' 为黑名单拒绝，TABNAME 列支持 CP 通配：
    "   可查 = 命中白名单行 且 不命中黑名单行（黑名单优先：先判先拒
    "   E/608；不在白名单 E/607——两条消息分开，运维可区分「没配白」与
    "   「被显式禁」）。
    " 不做硬编码回落：白名单行一个启用都没有就全拒——「清空 = 关闸」语义
    " 可预期，不留代码内隐式白名单漂移面；代价只是新环境上线先播种
    " （A4H 已播 SFLIGHT/SBOOK/SCARR/DD02L）。
    " 典型配法：PA* 放行整族 + PA0008 单拦一张。扩面/收面维护规则表即可。
    DATA: lt_allow TYPE STANDARD TABLE OF string WITH DEFAULT KEY,
          lt_deny  TYPE STANDARD TABLE OF string WITH DEFAULT KEY.
    SELECT tabname FROM zdyn_tab_rules
      WHERE query_deny = 'X'
      INTO TABLE @lt_deny.
    LOOP AT lt_deny INTO DATA(lv_deny).
      IF lv_name CP lv_deny.
        MESSAGE e608(zdyn_msg) WITH lv_name INTO ev_error.
        RETURN.
      ENDIF.
    ENDLOOP.
    SELECT tabname FROM zdyn_tab_rules
      WHERE query_allow = 'X'
      INTO TABLE @lt_allow.
    DATA lv_hit TYPE abap_bool.
    LOOP AT lt_allow INTO DATA(lv_pat).
      IF lv_name CP lv_pat.
        lv_hit = abap_true.
        EXIT.
      ENDIF.
    ENDLOOP.
    IF lv_hit = abap_false.
      MESSAGE e607(zdyn_msg) WITH lv_name INTO ev_error.
      RETURN.
    ENDIF.
    " 先查 DDIC：describe_by_name 对不存在的表会触发不可捕获的经典异常
    " TYPE_NOT_FOUND（CATCH cx_root 接不住），必须前置 existence check
    SELECT SINGLE @abap_true FROM dd02l
      WHERE tabname = @lv_name AND as4local = 'A'
      INTO @DATA(lv_exists).
    IF lv_exists = abap_false.
      MESSAGE e601(zdyn_msg) WITH lv_name INTO ev_error.
      RETURN.
    ENDIF.
    TRY.
        eo_struct ?= cl_abap_structdescr=>describe_by_name( lv_name ).
      CATCH cx_root INTO DATA(lx).
        CLEAR eo_struct.
        MESSAGE e605(zdyn_msg) WITH lv_name lx->get_text( ) INTO ev_error.
    ENDTRY.
  ENDMETHOD.


  METHOD query.
    CLEAR: ev_data, et_fields.

    DATA: lo_tab   TYPE REF TO cl_abap_structdescr,
          lo_line  TYPE REF TO cl_abap_structdescr,
          lr_data  TYPE REF TO data,
          lt_names TYPE tt_names,
          lt_cols  TYPE tt_names,
          ls_err   TYPE ts_error,
          lv_error TYPE string.

    " 1. 表结构（校验 + RTTI）
    get_table_structure( EXPORTING iv_tabname = query_table
                         IMPORTING ev_error   = lv_error
                                   eo_struct  = lo_tab ).
    IF lv_error IS NOT INITIAL.
      ls_err-error = lv_error.
      ev_data = /ui2/cl_json=>serialize( ls_err ).
      RETURN.
    ENDIF.

    " 2. 列解析（子集 / 全量）
    resolve_fields( EXPORTING io_struct = lo_tab
                              it_fields = it_fields
                    IMPORTING et_names  = lt_names
                              eo_struct = lo_line
                              et_cols   = lt_cols
                              ev_error  = lv_error ).
    IF lv_error IS NOT INITIAL.
      ls_err-error = lv_error.
      ev_data = /ui2/cl_json=>serialize( ls_err ).
      RETURN.
    ENDIF.

    " 3. 字段元数据（NO_DATA 模式也回填）
    et_fields = fill_meta( io_struct = lo_tab
                           it_names  = lt_names ).

    " 4. NO_DATA 模式：只回元数据，数据为空数组
    IF no_data <> space.
      ev_data = '[]'.
      RETURN.
    ENDIF.

    " 5. WHERE + 动态 SELECT（含分页）
    select_data( EXPORTING iv_tabname   = query_table
                           io_line_type = lo_line
                           it_where     = build_where( it_options )
                           it_cols      = lt_cols
                           iv_skip      = rowskips
                           iv_max       = rowcount
                 IMPORTING ev_error     = lv_error
                           er_data      = lr_data ).
    IF lv_error IS NOT INITIAL.
      ls_err-error = lv_error.
      ev_data = /ui2/cl_json=>serialize( ls_err ).
      RETURN.
    ENDIF.

    " 6. 行表 -> JSON
    ev_data = rows_to_json( lr_data ).

  ENDMETHOD.


  METHOD resolve_fields.
    CLEAR: et_names, eo_struct, et_cols, ev_error.
    eo_struct = io_struct.

    DATA: lv_field  TYPE string,
          lv_colstr TYPE string,
          lv_tab    TYPE string,
          lt_comps  TYPE cl_abap_structdescr=>component_table.

    lv_tab = io_struct->get_relative_name( ).

    LOOP AT it_fields ASSIGNING FIELD-SYMBOL(<fld>).
      lv_field = <fld>-fieldname.
      lv_field = to_upper( lv_field ).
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
        " 注意：et_names 正被 LOOP 遍历，不可 CLEAR 自身；只清产物并报错返回
        CLEAR: eo_struct, et_cols.
        MESSAGE e602(zdyn_msg) WITH lv_field lv_tab INTO ev_error.
        RETURN.
      ENDIF.
      APPEND <comp> TO lt_comps.
      " 列级 SELECT：拼逗号分隔的列清单（严格模式 @ 转义下的规范形态）
      IF lv_colstr IS INITIAL.
        lv_colstr = lv_field.
      ELSE.
        CONCATENATE lv_colstr ',' lv_field INTO lv_colstr SEPARATED BY space.
      ENDIF.
    ENDLOOP.
    APPEND lv_colstr TO et_cols.
    TRY.
        eo_struct = cl_abap_structdescr=>create( lt_comps ).
      CATCH cx_root INTO DATA(lx).
        CLEAR: eo_struct, et_cols.
        MESSAGE e603(zdyn_msg) WITH lx->get_text( ) INTO ev_error.
    ENDTRY.
  ENDMETHOD.


  METHOD flatten_components.
    " 递归展开嵌套结构（INCLUDE 在 RTTI 里呈现为 kind=struct 的组件）。
    " 基础类型直接追加；结构类型下钻一层，收集其字段组件（名字即真实字段名）。
    LOOP AT io_struct->get_components( ) ASSIGNING FIELD-SYMBOL(<comp>).
      IF <comp>-type->kind = cl_abap_typedescr=>kind_struct.
        DATA(lo_sub) = CAST cl_abap_structdescr( <comp>-type ).
        APPEND LINES OF flatten_components( lo_sub ) TO rt_comps.
      ELSE.
        APPEND <comp> TO rt_comps.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD rows_to_json.
    FIELD-SYMBOLS <lt_tab> TYPE STANDARD TABLE.
    ASSIGN ir_data->* TO <lt_tab>.
    " 不传 pretty_name：保留原始字段名（大写）
    rv_json = /ui2/cl_json=>serialize( data     = <lt_tab>
                                       compress = abap_true ).
  ENDMETHOD.


  METHOD select_data.
    CLEAR: ev_error, er_data.

    DATA: lv_skip TYPE i,
          lv_up   TYPE i.

    FIELD-SYMBOLS <lt_tab> TYPE STANDARD TABLE.

    " 行数归一化：负数按 0；rowcount=0 兜底 100000 行
    lv_skip = iv_skip.
    IF lv_skip < 0.
      lv_skip = 0.
    ENDIF.
    IF iv_max > 0.
      lv_up = iv_max.
    ELSE.
      lv_up = 100000.
    ENDIF.

    DATA(lo_table) = cl_abap_tabledescr=>create(
                       p_line_type  = io_line_type
                       p_table_kind = cl_abap_tabledescr=>tablekind_std ).
    CREATE DATA er_data TYPE HANDLE lo_table.
    ASSIGN er_data->* TO <lt_tab>.
    TRY.
        IF it_cols IS INITIAL.
          " 全量：SELECT * + 完整表结构；OFFSET 需 ORDER BY（7.52 语法要求），
          " 用主键排序保证分页顺序稳定
          SELECT * FROM (iv_tabname)
            WHERE (it_where)
            ORDER BY PRIMARY KEY
            INTO CORRESPONDING FIELDS OF TABLE @<lt_tab>
            UP TO @lv_up ROWS OFFSET @lv_skip.
        ELSE.
          " 列级 SELECT：只从数据库取请求的字段；按所选字段排序（列级无法保证
          " 主键齐全，用所选列排序即可在同一子集翻页间保持稳定）
          SELECT (it_cols) FROM (iv_tabname)
            WHERE (it_where)
            ORDER BY (it_cols)
            INTO CORRESPONDING FIELDS OF TABLE @<lt_tab>
            UP TO @lv_up ROWS OFFSET @lv_skip.
        ENDIF.
      CATCH cx_root INTO DATA(lx).
        CLEAR er_data.
        MESSAGE e604(zdyn_msg) WITH iv_tabname lx->get_text( ) INTO ev_error.
        RETURN.
    ENDTRY.
  ENDMETHOD.
ENDCLASS.
