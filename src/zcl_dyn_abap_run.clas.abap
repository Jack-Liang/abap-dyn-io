CLASS zcl_dyn_abap_run DEFINITION
  PUBLIC
  FINAL
  CREATE PRIVATE.

  PUBLIC SECTION.
*----------------------------------------------------------------------*
* 内存执行编排器（FINAL，依赖注入）：GENERATE SUBROUTINE POOL + PERFORM，
* 不落任何仓库对象（TADIR / TRDIR 查不到）。
*
*   IV_SOURCE : 只写方法体语句，不要自带 PROGRAM. / FORM / ENDFORM.；
*               结果赋值给 cv_out 带回。
*   IV_RUNMODE（D4）：'RUN' 生成并执行 / 'GEN' 生成不执行 / 'CHK' 仅语法
*               检查（SYNTAX-CHECK，不生成 load、不占临时池名额）
*   IV_MAXLINE: 源码行数上限（含空行）
*
*   信封：success + count = 调用方源码行数（不含包装行）+ msg_no(700-712)
*   ev_prog = 临时池名（如 %_T00021，CHK 模式为空）；ev_out = cv_out 值
*   （运行期出错时保留出错前已赋的值）。
*
*   授权走 ZIF_DYN_AUTHORITY（OBJNAME 固定 ZAI_DYN，勿改——改了所有按
*   旧值授出的 S_DEVELOP 一次性失效）。
*   运行期异常：TRY/CATCH 包住 PERFORM，异常跨程序边界传回后取
*   previous->get_text( )，转 710 文本返回，不产生 ST22 dump；只能兜住
*   基于类的异常（ASSERT 失败 / MESSAGE A,X / 内核错误仍 dump）。
*   入口审计走 BAL + 入口 LOG-POINT（ZDYN_CONTROL SUBKEY 'RUN'，默认 OFF）。
*----------------------------------------------------------------------*
    CLASS-METHODS create
      IMPORTING io_auth            TYPE REF TO zif_dyn_authority OPTIONAL
                io_audit           TYPE REF TO zif_dyn_audit OPTIONAL
      RETURNING VALUE(ro_instance) TYPE REF TO zcl_dyn_abap_run.

    " 运行模式（D4）：方法参数不接受 TYPE c LENGTH n 直写，用类内局部类型
    TYPES ty_runmode TYPE c LENGTH 3.

    METHODS run
      IMPORTING iv_source  TYPE string
                iv_runmode TYPE ty_runmode DEFAULT 'RUN'
                iv_maxline TYPE i DEFAULT 500
      EXPORTING es_result  TYPE zdyn_s_result
                ev_prog    TYPE progname
                ev_out     TYPE string.

  PRIVATE SECTION.
    TYPES ty_lines TYPE STANDARD TABLE OF string WITH DEFAULT KEY.

    DATA: mo_auth  TYPE REF TO zif_dyn_authority,
          mo_audit TYPE REF TO zif_dyn_audit.

    METHODS constructor
      IMPORTING io_auth  TYPE REF TO zif_dyn_authority OPTIONAL
                io_audit TYPE REF TO zif_dyn_audit OPTIONAL.

    " 步骤方法化（D5）：wrap / limit / syntax / generate / execute
    METHODS normalize
      IMPORTING iv_source   TYPE string
      RETURNING VALUE(rt_lines) TYPE ty_lines.

    METHODS check_wrapper
      IMPORTING it_user        TYPE ty_lines
      RETURNING VALUE(rv_bad)  TYPE abap_bool.

    METHODS wrap
      IMPORTING it_user   TYPE ty_lines
      EXPORTING et_src    TYPE ty_lines
                ev_pad    TYPE i
                ev_lines  TYPE i.

    METHODS syntax_check
      IMPORTING it_src    TYPE ty_lines
                iv_pad    TYPE i
      EXPORTING ev_error  TYPE abap_bool
                ev_msg    TYPE string
                ev_line   TYPE i
                ev_word   TYPE string.

    METHODS generate
      IMPORTING it_src    TYPE ty_lines
                iv_pad    TYPE i
      EXPORTING ev_error  TYPE abap_bool
                ev_subrc  TYPE i
                ev_msg    TYPE string
                ev_line   TYPE i
                ev_word   TYPE string
                ev_prog   TYPE progname.

    METHODS execute_pool
      IMPORTING iv_prog   TYPE progname
      EXPORTING ev_error  TYPE abap_bool
                ev_msg    TYPE string
                ev_out    TYPE string.

    METHODS fail
      IMPORTING iv_no     TYPE symsgno
                iv_v1     TYPE any OPTIONAL
                iv_v2     TYPE any OPTIONAL
                iv_v3     TYPE any OPTIONAL
                iv_detail TYPE clike OPTIONAL
      CHANGING  cs_result TYPE zdyn_s_result.
ENDCLASS.



CLASS zcl_dyn_abap_run IMPLEMENTATION.


  METHOD create.
    ro_instance = NEW zcl_dyn_abap_run( io_auth = io_auth io_audit = io_audit ).
  ENDMETHOD.


  METHOD constructor.
    mo_auth = io_auth.
    mo_audit = io_audit.
    IF mo_auth IS NOT BOUND.
      mo_auth = NEW zcl_dyn_auth_sap( ).
    ENDIF.
    IF mo_audit IS NOT BOUND.
      mo_audit = NEW zcl_dyn_audit_bal( ).
    ENDIF.
  ENDMETHOD.


  METHOD run.
    DATA: lt_user TYPE ty_lines,
          lt_src  TYPE ty_lines,
          lv_pad  TYPE i,
          lv_lines TYPE i,
          lv_err  TYPE abap_bool,
          lv_msg  TYPE string,
          lv_line TYPE i,
          lv_word TYPE string,
          lv_prog TYPE progname,
          lv_out  TYPE string.
    CLEAR: es_result, ev_prog, ev_out.
    " 入口完整载荷留痕（检查点组 ZDYN_CONTROL，SAAB/API 按需开；默认 OFF = 无操作）
    LOG-POINT ID zdyn_control SUBKEY 'RUN' FIELDS iv_runmode iv_source.

    " 模式归一（大小写不敏感；非法值 -> 712）
    DATA(lv_mode) = to_upper( iv_runmode ).
    IF lv_mode <> 'RUN' AND lv_mode <> 'GEN' AND lv_mode <> 'CHK'.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_r_runmode_invalid
            iv_v1 = iv_runmode CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    IF iv_source IS INITIAL.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_r_source_empty CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    " 授权（OBJNAME 固定 ZAI_DYN；替身可注入）
    IF mo_auth->check_s_develop( ) = abap_false.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_r_s_develop_missing CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    " BAL 审计入口（完整载荷留痕见入口 LOG-POINT，SUBKEY 'RUN'）
    es_result-log_id = mo_audit->log_call( iv_tool          = 'RUN'
                                           iv_params_summary = |chars={ strlen( iv_source ) }| ).

    " 步骤 1：CRLF 归一 + 拆行（行尾 0D 不得混入生成源码）
    lt_user = normalize( iv_source ).
    " 步骤 2：包装语句拒绝（会生成嵌套 PROGRAM/FORM）
    IF check_wrapper( lt_user ) = abap_true.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_r_wrapper_rejected CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    " 步骤 3：包装 + 行数上限
    wrap( EXPORTING it_user = lt_user IMPORTING et_src = lt_src ev_pad = lv_pad ev_lines = lv_lines ).
    IF lv_lines = 0.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_r_no_statement CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    es_result-count = lv_lines.
    IF lv_lines > iv_maxline.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_r_too_long
            iv_v1 = lv_lines iv_v2 = iv_maxline CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.

    " 步骤 4：CHK —— 仅语法检查，不生成 load、不占临时池名额
    IF lv_mode = 'CHK'.
      syntax_check( EXPORTING it_src = lt_src iv_pad = lv_pad
                    IMPORTING ev_error = lv_err ev_msg = lv_msg
                              ev_line = lv_line ev_word = lv_word ).
      IF lv_err = abap_true.
        fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_r_syntax_error
              iv_v1 = lv_line iv_v2 = lv_word iv_detail = lv_msg CHANGING cs_result = es_result ).
      ELSE.
        es_result-success = abap_true.
        es_result-msg_no = zif_dyn_msg_no=>c_no_r_check_passed.
        es_result-message = zcl_dyn_message=>success( iv_no = zif_dyn_msg_no=>c_no_r_check_passed
                                                      iv_v1 = lv_lines ).
      ENDIF.
      RETURN.
    ENDIF.

    " 步骤 5：GEN / RUN —— 生成临时池（首行 PROGRAM. 不可省，否则 GENERATE 4）
    DATA lv_subrc TYPE i.
    generate( EXPORTING it_src = lt_src iv_pad = lv_pad
              IMPORTING ev_error = lv_err ev_subrc = lv_subrc ev_msg = lv_msg
                        ev_line = lv_line ev_word = lv_word ev_prog = lv_prog ).
    ev_prog = lv_prog.
    IF lv_err = abap_true.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_r_generate_failed
            iv_v1 = lv_subrc iv_v2 = lv_line iv_v3 = lv_word
            iv_detail = lv_msg CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    IF lv_mode = 'GEN'.
      es_result-success = abap_true.
      es_result-msg_no = zif_dyn_msg_no=>c_no_r_compiled.
      es_result-message = zcl_dyn_message=>success( iv_no = zif_dyn_msg_no=>c_no_r_compiled
                                                    iv_v1 = lv_lines iv_v2 = lv_prog ).
      RETURN.
    ENDIF.

    " 步骤 6：RUN —— 执行
    execute_pool( EXPORTING iv_prog = lv_prog IMPORTING ev_error = lv_err ev_msg = lv_msg ev_out = lv_out ).
    ev_out = lv_out.
    IF lv_err = abap_true.
      fail( EXPORTING iv_no = zif_dyn_msg_no=>c_no_r_runtime_error iv_detail = lv_msg CHANGING cs_result = es_result ).
      RETURN.
    ENDIF.
    es_result-success = abap_true.
    es_result-msg_no = zif_dyn_msg_no=>c_no_r_executed.
    es_result-message = zcl_dyn_message=>success( iv_no = zif_dyn_msg_no=>c_no_r_executed
                                                  iv_v1 = lv_lines iv_v2 = lv_prog ).
  ENDMETHOD.


  METHOD normalize.
    DATA lv_data TYPE string.
    DATA lv_crlf TYPE string.
    DATA lv_cr TYPE string.
    " CRLF 归一，否则行尾 0D 会带进生成的源码里
    lv_data = iv_source.
    lv_crlf = cl_abap_char_utilities=>cr_lf.
    lv_cr = substring( val = lv_crlf len = 1 ).
    REPLACE ALL OCCURRENCES OF lv_crlf IN lv_data WITH cl_abap_char_utilities=>newline.
    REPLACE ALL OCCURRENCES OF lv_cr IN lv_data WITH space.
    SPLIT lv_data AT cl_abap_char_utilities=>newline INTO TABLE rt_lines.
  ENDMETHOD.


  METHOD check_wrapper.
    DATA lv_line TYPE string.
    DATA lv_first TYPE string.
    DATA lv_len TYPE i.
    LOOP AT it_user INTO lv_line.
      SHIFT lv_line LEFT DELETING LEADING space.
      IF lv_line IS NOT INITIAL.
        lv_len = strlen( lv_line ).
        IF lv_len > 10.
          lv_len = 10.
        ENDIF.
        lv_first = to_upper( substring( val = lv_line len = lv_len ) ).
        EXIT.
      ENDIF.
    ENDLOOP.
    IF lv_first CP 'PROGRAM*' OR lv_first CP 'REPORT*' OR lv_first CP 'FORM *'.
      rv_bad = abap_true.
    ENDIF.
  ENDMETHOD.


  METHOD wrap.
    DATA lv_line TYPE string.
    APPEND 'PROGRAM.' TO et_src.
    APPEND 'FORM run CHANGING cv_out TYPE string.' TO et_src.
    ev_pad = lines( et_src ).   " 用户第 1 行 = 池源码第 ev_pad + 1 行
    LOOP AT it_user INTO lv_line.
      ev_lines = ev_lines + 1.
      APPEND |  { lv_line }| TO et_src.
    ENDLOOP.
    " PERFORM ... IF FOUND 不重置 sy-subrc：用户最后一条语句若留下 subrc<>0
    " （如空表 LOOP AT），会泄漏给 execute_pool 误报 710 池丢失——成功路径归零
    APPEND '  sy-subrc = 0.' TO et_src.
    APPEND 'ENDFORM.' TO et_src.
  ENDMETHOD.


  METHOD syntax_check.
    DATA lv_msg TYPE string.
    DATA lv_ln TYPE i.
    DATA lv_wd TYPE string.
    DATA lv_off TYPE i.
    SYNTAX-CHECK FOR it_src MESSAGE lv_msg LINE lv_ln WORD lv_wd
      OFFSET lv_off PROGRAM sy-repid.
    IF sy-subrc <> 0.
      ev_error = abap_true.
      ev_msg = lv_msg.
      " 行号换算回调用方源码行号（减包装行数）
      ev_line = lv_ln - iv_pad.
      ev_word = lv_wd.
    ENDIF.
  ENDMETHOD.


  METHOD generate.
    DATA lv_msg TYPE string.
    DATA lv_ln TYPE i.
    DATA lv_wd TYPE string.
    DATA lv_prog TYPE progname.
    " 防御分支（编排器已预校验 703；abaplint 对 GENERATE 操作数不记读，
    " 此处显式使用 it_src）
    IF it_src IS INITIAL.
      ev_error = abap_true.
      ev_subrc = 4.
      RETURN.
    ENDIF.
    GENERATE SUBROUTINE POOL it_src NAME lv_prog
      MESSAGE lv_msg LINE lv_ln WORD lv_wd.
    ev_subrc = sy-subrc.
    IF sy-subrc <> 0.
      ev_error = abap_true.
      ev_msg = lv_msg.
      ev_line = lv_ln - iv_pad.
      ev_word = lv_wd.
      RETURN.
    ENDIF.
    ev_prog = lv_prog.
  ENDMETHOD.


  METHOD execute_pool.
    DATA lv_out TYPE string.
    DATA lx_err TYPE REF TO cx_root.
    TRY.
        PERFORM run IN PROGRAM (iv_prog) CHANGING lv_out IF FOUND.
        IF sy-subrc <> 0.
          ev_error = abap_true.
          ev_msg = zcl_dyn_message=>error( iv_no = zif_dyn_msg_no=>c_no_r_pool_missing iv_v1 = iv_prog ).
          RETURN.
        ENDIF.
      CATCH cx_root INTO lx_err.
        " 跨过程传播后 get_text( ) 只剩包装语，真因在 previous
        DATA lv_msg TYPE string.
        lv_msg = lx_err->get_text( ).
        IF lx_err->previous IS BOUND.
          lv_msg = lx_err->previous->get_text( ).
        ENDIF.
        ev_out = lv_out.
        ev_error = abap_true.
        ev_msg = lv_msg.
        RETURN.
    ENDTRY.
    ev_out = lv_out.
  ENDMETHOD.


  METHOD fail.
    " 信封失败形态唯一事实源在 ZCL_DYN_MESSAGE（评审 2026-12-15 P3）
    zcl_dyn_message=>fill_error( EXPORTING iv_no     = iv_no
                                           iv_v1     = iv_v1
                                           iv_v2     = iv_v2
                                           iv_v3     = iv_v3
                                           iv_detail = iv_detail
                                 CHANGING  cs_result = cs_result ).
  ENDMETHOD.
ENDCLASS.

