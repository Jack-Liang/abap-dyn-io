CLASS zcl_abap_runner DEFINITION
  PUBLIC
  CREATE PUBLIC.

  PUBLIC SECTION.
*----------------------------------------------------------------------*
* 在内存里生成并执行一段 ABAP（GENERATE SUBROUTINE POOL），不落任何
* 仓库对象：运行结束/会话结束即消失，TADIR / TRDIR 查不到。
* RFC 入口见函数模块 ZFM_ABAP_RUN_MEM（薄壳）。
*
*   IV_SOURCE  : 只写方法体语句，不要自带 PROGRAM. / FORM / ENDFORM.
*                要把结果带回，赋值给字符串变量 cv_out。
*   IV_TEST    : ' ' 生成并执行
*                'X' 生成但不执行（验证 GENERATE 阶段）
*                'C' 仅语法检查（SYNTAX-CHECK，不生成 load、不占临时池名额）
*   IV_MAXLINE : 源码行数上限
*
*   rs_result-prog  : 临时池名（如 %_T00021），C 模式为空
*   rs_result-lines : 调用方源码行数（不含包装行）
*   rs_result-out   : cv_out 的值（运行期出错时保留出错前已赋的值）
*
* 对外文本一律取自消息类 ZDYN_MSG 700-711（经 ZCL_DYN_MESSAGE）：
*   失败 "E: ..."，成功 "OK: ..."；判断成败看前缀。
* 运行时异常：TRY/CATCH 写在调用方（PERFORM 外层），异常跨程序边界传回，
*   转成 "E: runtime error ..." 返回，不产生 ST22 dump。
*   注意 1：跨过程捕获后 get_text( ) 只剩包装语，真因在 lx->previous 里。
*   注意 2：只能兜住"基于类的异常"；ASSERT 失败、MESSAGE TYPE 'A'/'X'、
*   内核级错误仍会 dump。
*----------------------------------------------------------------------*
    TYPES: BEGIN OF ty_result,
             prog  TYPE progname,
             msg   TYPE string,
             lines TYPE i,
             out   TYPE string,
           END OF ty_result.

    METHODS run
      IMPORTING iv_source        TYPE string
                iv_test          TYPE char1 DEFAULT ' '
                iv_maxline       TYPE i DEFAULT 500
      RETURNING VALUE(rs_result) TYPE ty_result.

  PRIVATE SECTION.
    TYPES: ty_lines TYPE STANDARD TABLE OF string WITH DEFAULT KEY.

    METHODS check_wrapper
      IMPORTING it_user        TYPE ty_lines
      RETURNING VALUE(rv_bad)  TYPE abap_bool.

    METHODS build_pool_source
      IMPORTING it_user        TYPE ty_lines
      EXPORTING et_src         TYPE ty_lines
                ev_pad         TYPE i
                ev_lines       TYPE i.
ENDCLASS.



CLASS zcl_abap_runner IMPLEMENTATION.

  METHOD run.
    DATA: lt_user TYPE ty_lines,
          lt_src  TYPE ty_lines,
          lv_data TYPE string,
          lv_crlf TYPE string,
          lv_cr   TYPE string,
          lv_prog TYPE progname,
          lv_msg  TYPE string,
          lv_out  TYPE string,
          lv_ln   TYPE i,
          lv_wd   TYPE string,
          lv_off  TYPE i,
          lv_pad  TYPE i,
          lv_auth TYPE i,
          lx_err  TYPE REF TO cx_root.

    IF iv_source IS INITIAL.
      rs_result-msg = zcl_dyn_message=>error( iv_no = 700 ).
      RETURN.
    ENDIF.

*   授权对象沿用 ZFM_ABAP_RUN_MEM：搬到类里不改 OBJNAME，
*   否则所有已按该对象授出的权限会一次性失效
    AUTHORITY-CHECK OBJECT 'S_DEVELOP'
      ID 'DEVCLASS' FIELD '$TMP'
      ID 'OBJTYPE'  FIELD 'PROG'
      ID 'OBJNAME'  FIELD 'ZFM_ABAP_RUN_MEM'
      ID 'P_GROUP'  FIELD ' '
      ID 'ACTVT'    FIELD '01'.
    lv_auth = sy-subrc.
    IF lv_auth <> 0.
      rs_result-msg = zcl_dyn_message=>error( iv_no = 701 iv_v1 = lv_auth ).
      RETURN.
    ENDIF.

*-- CRLF 归一，否则行尾 0D 会带进生成的源码里 ------------------------
    lv_data = iv_source.
    lv_crlf = cl_abap_char_utilities=>cr_lf.
    lv_cr   = substring( val = lv_crlf len = 1 ).
    REPLACE ALL OCCURRENCES OF lv_crlf IN lv_data WITH cl_abap_char_utilities=>newline.
    REPLACE ALL OCCURRENCES OF lv_cr   IN lv_data WITH space.
    SPLIT lv_data AT cl_abap_char_utilities=>newline INTO TABLE lt_user.

*-- 不允许多余的包装语句（会生成嵌套的 PROGRAM/FORM）----------------
    IF check_wrapper( lt_user ) = abap_true.
      rs_result-msg = zcl_dyn_message=>error( iv_no = 702 ).
      RETURN.
    ENDIF.

*-- 组装临时子程序池源码 --------------------------------------------
    build_pool_source( EXPORTING it_user  = lt_user
                       IMPORTING et_src   = lt_src
                                 ev_pad   = lv_pad
                                 ev_lines = rs_result-lines ).
    IF rs_result-lines = 0.
      rs_result-msg = zcl_dyn_message=>error( iv_no = 703 ).
      RETURN.
    ENDIF.
    IF rs_result-lines > iv_maxline.
      rs_result-msg = zcl_dyn_message=>error( iv_no = 704 iv_v1 = rs_result-lines
                                              iv_v2 = iv_maxline ).
      RETURN.
    ENDIF.

*-- 仅语法检查：不生成 load、不占临时池名额 ------------------------
    IF iv_test = 'C'.
      SYNTAX-CHECK FOR lt_src MESSAGE lv_msg LINE lv_ln WORD lv_wd
        OFFSET lv_off PROGRAM sy-repid.
      IF sy-subrc <> 0.
        rs_result-msg = zcl_dyn_message=>error( iv_no = 705 iv_v1 = lv_ln - lv_pad
                                                iv_v2 = lv_wd iv_detail = lv_msg ).
      ELSE.
        rs_result-msg = zcl_dyn_message=>success( iv_no = 706 iv_v1 = rs_result-lines ).
      ENDIF.
      RETURN.
    ENDIF.

*-- 生成临时池 ------------------------------------------------------
*   首行 PROGRAM. 不可省，否则 GENERATE 返回 4
    GENERATE SUBROUTINE POOL lt_src NAME lv_prog
      MESSAGE lv_msg LINE lv_ln WORD lv_wd.
    rs_result-prog = lv_prog.
    IF sy-subrc <> 0.
      rs_result-msg = zcl_dyn_message=>error( iv_no = 707 iv_v1 = sy-subrc
                                              iv_v2 = lv_ln - lv_pad
                                              iv_v3 = lv_wd iv_detail = lv_msg ).
      RETURN.
    ENDIF.

    IF iv_test = 'X'.
      rs_result-msg = zcl_dyn_message=>success( iv_no = 708 iv_v1 = rs_result-lines
                                                iv_v2 = lv_prog ).
      RETURN.
    ENDIF.

*-- 执行 ------------------------------------------------------------
    TRY.
        PERFORM run IN PROGRAM (lv_prog) CHANGING lv_out IF FOUND.
        IF sy-subrc <> 0.
          rs_result-msg = zcl_dyn_message=>error( iv_no = 709 iv_v1 = lv_prog ).
          RETURN.
        ENDIF.
      CATCH cx_root INTO lx_err.
*       跨过程传播后 get_text( ) 只剩包装语，真因在 previous
        lv_msg = lx_err->get_text( ).
        IF lx_err->previous IS BOUND.
          lv_msg = lx_err->previous->get_text( ).
        ENDIF.
        rs_result-out = lv_out.
        rs_result-msg = zcl_dyn_message=>error( iv_no = 710 iv_detail = lv_msg ).
        RETURN.
    ENDTRY.

    rs_result-out = lv_out.
    rs_result-msg = zcl_dyn_message=>success( iv_no = 711 iv_v1 = rs_result-lines
                                              iv_v2 = lv_prog ).
  ENDMETHOD.


  METHOD check_wrapper.
    DATA: lv_line  TYPE string,
          lv_first TYPE string,
          lv_len   TYPE i.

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


  METHOD build_pool_source.
    DATA: lv_line TYPE string.

    APPEND 'PROGRAM.' TO et_src.
    APPEND 'FORM run CHANGING cv_out TYPE string.' TO et_src.
    ev_pad = lines( et_src ).   " 用户第 1 行 = 池源码第 ev_pad + 1 行

    LOOP AT it_user INTO lv_line.
      ev_lines = ev_lines + 1.
      APPEND |  { lv_line }| TO et_src.
    ENDLOOP.

    APPEND 'ENDFORM.' TO et_src.
  ENDMETHOD.

ENDCLASS.

